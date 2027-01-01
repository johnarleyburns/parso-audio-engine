//
//  CachingResourceLoader.swift
//  Shared `AVAssetResourceLoaderDelegate` that streams a remote audio file
//  through a sparse on-disk cache. Generalized from Tonearm
//  `CachingResourceLoader` (the superset — `headers:`, `warm(upTo:)`, byte-range
//  fallback, redirect resolution, shared `URLSession`) and Voxglass's near-copy.
//  Authored by John Arley Burns and relicensed MIT — see ATTRIBUTION.md and
//  docs/UNIFICATION_PLAN.md §3.
//
//  The store and the cache-key strategy are injected so each app keeps its own
//  cache directory and on-disk key identity.
//
#if !os(watchOS)
import Foundation
@preconcurrency import AVFoundation

public struct CachingResourceLoaderConfig: Sendable {
    /// Custom URL scheme the `AVURLAsset` is built with and this loader answers.
    public var scheme: String
    /// Extra request headers (Tonearm's remote providers need auth; Voxglass
    /// passes none).
    public var headers: [String: String]
    public var keyStrategy: CacheKeyStrategy
    public var requestTimeout: TimeInterval
    public var resourceTimeout: TimeInterval
    public var chunkSize: Int
    /// How long to wait before each reconnect when the connection drops. The
    /// list starts over whenever new bytes arrive, so it bounds one outage, not
    /// the whole file. Until this loader has received anything, only the first
    /// two entries are used: starting playback while offline should say so
    /// quickly. Empty disables reconnecting.
    public var reconnectDelays: [TimeInterval]

    public static let defaultReconnectDelays: [TimeInterval] = [0.5, 1, 2, 4, 8, 15]

    public init(scheme: String,
                headers: [String: String] = [:],
                keyStrategy: CacheKeyStrategy = .sha256WithExtension,
                requestTimeout: TimeInterval = 30,
                resourceTimeout: TimeInterval = 3600,
                chunkSize: Int = 32 * 1024,
                reconnectDelays: [TimeInterval] = CachingResourceLoaderConfig.defaultReconnectDelays) {
        self.scheme = scheme
        self.headers = headers
        self.keyStrategy = keyStrategy
        self.requestTimeout = requestTimeout
        self.resourceTimeout = resourceTimeout
        self.chunkSize = chunkSize
        self.reconnectDelays = reconnectDelays
    }
}

public final class CachingResourceLoader: NSObject, @unchecked Sendable, AVAssetResourceLoaderDelegate {

    let originalURL: URL
    let store: SparseCacheStore
    let config: CachingResourceLoaderConfig
    public let cacheKey: String

    private let stateLock = NSLock()
    private var inFlight: [Task<Void, Never>] = []
    private var didShutdown = false
    private var fileHandle: FileHandle?
    /// The cache-entry generation `fileHandle` was opened for. A removed entry's
    /// handle still points at the deleted file, so it must not be reused.
    private var fileHandleGeneration = 0
    private var hasReceivedBytes = false
    private var resolvedURL: URL?
    private var resolvedContentType: String?
    private var resolvedSupportsByteRanges = true

    /// Optional injectable session (tests supply one backed by a `URLProtocol`
    /// stub). Defaults to a process-shared session so loaders don't leak one
    /// each.
    let session: URLSession

    private static let sharedSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 3600
        return URLSession(configuration: cfg)
    }()

    public init(originalURL: URL,
                store: SparseCacheStore,
                config: CachingResourceLoaderConfig,
                session: URLSession? = nil) {
        self.originalURL = RemoteAudioURL.networkURL(for: originalURL, customScheme: config.scheme)
        self.store = store
        self.config = config
        self.cacheKey = config.keyStrategy.key(self.originalURL)
        self.session = session ?? Self.sharedSession
        super.init()
    }

    deinit { if let h = fileHandle { try? h.close() } }

    /// Rewrites a remote URL to this loader's custom scheme.
    public static func cacheURL(for remote: URL, scheme: String) -> URL {
        RemoteAudioURL.cacheURL(for: remote, scheme: scheme)
    }

    public func shutdown() {
        stateLock.lock()
        didShutdown = true
        let tasks = inFlight
        inFlight.removeAll()
        // Close under the lock: `writeFile` also holds it, so the handle can
        // never be closed in the middle of a write. A request that is still
        // being served then finds `didShutdown` set and stops touching disk
        // instead of writing through a closed `FileHandle` (which raises an
        // Objective-C exception that `try?` cannot catch).
        if let h = fileHandle {
            try? h.close()
            fileHandle = nil
        }
        stateLock.unlock()
        tasks.forEach { $0.cancel() }
    }

    // MARK: - AVAssetResourceLoaderDelegate

    public func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                               shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        stateLock.lock()
        guard !didShutdown else { stateLock.unlock(); return false }
        let box = LoadingRequestBox(loadingRequest)
        let task = Task { [weak self, box] in
            guard let self else { return }
            await self.handle(box.value)
        }
        inFlight.append(task)
        stateLock.unlock()
        return true
    }

    public func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                               didCancel loadingRequest: AVAssetResourceLoadingRequest) { }

    private func handle(_ request: AVAssetResourceLoadingRequest) async {
        guard !request.isCancelled else { return }
        do {
            let total = try await ensureResolvedLength()
            guard !request.isCancelled else { return }
            if let info = request.contentInformationRequest {
                info.contentLength = total
                info.isByteRangeAccessSupported = supportsByteRanges
                info.contentType = contentType
            }
            if let dataRequest = request.dataRequest, !request.isCancelled {
                try await serve(dataRequest, total: total)
            }
            guard !request.isCancelled else { return }
            request.finishLoading()
        } catch is CancellationError {
        } catch {
            request.finishLoading(with: error)
        }
    }

    // MARK: - Content type / byte-range state

    private var contentType: String {
        withLock { resolvedContentType } ?? RemoteAudioURL.contentTypeUTI(for: originalURL)
    }

    private var supportsByteRanges: Bool { withLock { resolvedSupportsByteRanges } }

    private func withLock<T>(_ body: () -> T) -> T {
        stateLock.lock(); defer { stateLock.unlock() }
        return body()
    }

    // MARK: - Content-length probe

    private func ensureResolvedLength() async throws -> Int64 {
        if let cached = await store.totalBytes(for: cacheKey), cached > 0 { return cached }
        var request = URLRequest(url: originalURL)
        for (f, v) in config.headers { request.setValue(v, forHTTPHeaderField: f) }
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        var failures = 0
        var probed: HTTPURLResponse?
        while probed == nil {
            do {
                let (_, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                if StreamReconnectPolicy.isTransient(statusCode: http.statusCode) {
                    throw TransientStatusError()
                }
                probed = http
            } catch {
                guard try await waitToReconnect(after: error, failures: failures) else {
                    throw error is TransientStatusError ? URLError(.badServerResponse) : error
                }
                failures += 1
            }
        }
        guard let http = probed else { throw URLError(.badServerResponse) }
        withLock {
            resolvedURL = http.url ?? originalURL
            if let mime = http.value(forHTTPHeaderField: "Content-Type")?
                .split(separator: ";", maxSplits: 1).first.map(String.init),
               let uti = utiForMIME(mime) {
                resolvedContentType = uti
            }
        }
        guard let probe = RemoteStreamingResponsePolicy.probeResult(
            statusCode: http.statusCode,
            contentRange: http.value(forHTTPHeaderField: "Content-Range"),
            expectedContentLength: http.expectedContentLength
        ) else {
            // HTTP 200 with no usable length: archive.org's on-the-fly
            // derivative files (and some CDN edges that ignore a `0-0` range)
            // answer chunked / `Content-Length`-less. Treat the resource as a
            // non-seekable full-body stream instead of failing playback.
            if http.statusCode == 200 {
                withLock { resolvedSupportsByteRanges = false }
                return 0
            }
            throw URLError(.badServerResponse)
        }
        withLock { resolvedSupportsByteRanges = probe.supportsByteRanges }
        if probe.totalBytes > 0 { await store.setContentLength(probe.totalBytes, for: cacheKey) }
        return probe.totalBytes
    }

    private func utiForMIME(_ mime: String) -> String? {
        switch mime.lowercased() {
        case "audio/mpeg", "audio/mp3": return "public.mp3"
        case "audio/mp4", "audio/aac", "audio/x-m4a": return "public.mpeg-4-audio"
        case "audio/flac", "audio/x-flac": return "org.xiph.flac"
        case "audio/wav", "audio/x-wav": return "com.microsoft.waveform-audio"
        case "audio/aiff", "audio/x-aiff": return "public.aiff-audio"
        default: return nil
        }
    }

    // MARK: - Progressive serve

    func serve(_ dr: ResourceServeSink, total: Int64) async throws {
        let start = dr.serveCurrentOffset
        var endRequested: Int64 = dr.serveRequestsAllDataToEnd
            ? (total > 0 ? total : Int64.max)
            : start + Int64(dr.serveRequestedLength)
        if total > 0 { endRequested = min(endRequested, total) }
        guard endRequested > start else { return }

        let fileURL = await store.fileURL(for: cacheKey)
        var cursor = start
        var failures = 0
        while cursor < endRequested {
            try Task.checkCancellation()

            let cachedContiguous = await store.cachedContiguousBytes(for: cacheKey, from: cursor)
            if cachedContiguous > 0 {
                let chunkEnd = min(cursor + cachedContiguous, endRequested)
                if let data = readFile(fileURL, offset: cursor, length: chunkEnd - cursor), !data.isEmpty {
                    dr.serveRespond(with: data)
                    cursor += Int64(data.count)
                    continue
                }
            }

            // Read after the cache check, which may itself drop a damaged entry.
            let generation = await store.generation(for: cacheKey)
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                FileManager.default.createFile(atPath: fileURL.path, contents: nil)
            }
            let attemptStart = cursor
            do {
                let reachedEnd = try await streamBody(
                    to: dr, fileURL: fileURL, generation: generation,
                    cursor: &cursor, endRequested: &endRequested, total: total)
                if reachedEnd || cursor >= endRequested { break }
                // The body ended early without an error: same as a drop.
                throw URLError(.networkConnectionLost)
            } catch {
                // A server that ignores ranges cannot continue from the middle.
                guard cursor == 0 || supportsByteRanges else { throw error }
                if cursor > attemptStart { failures = 0 }
                guard try await waitToReconnect(after: error, failures: failures) else {
                    throw error is TransientStatusError ? URLError(.badServerResponse) : error
                }
                failures += 1
            }
        }
    }

    /// One network request from `cursor`, written to the cache and handed to the
    /// player as it arrives. Whatever reached the disk is recorded even when the
    /// connection drops, so a reconnect or a later play never fetches it again.
    /// Returns true when a length-less stream was read to its end.
    private func streamBody(to dr: ResourceServeSink, fileURL: URL, generation: Int,
                            cursor: inout Int64, endRequested: inout Int64, total: Int64) async throws -> Bool {
        let rangeHeader: String
        if endRequested < Int64.max && total > 0 {
            rangeHeader = "bytes=\(cursor)-\(endRequested - 1)"
        } else if total > 0, cursor < total {
            rangeHeader = "bytes=\(cursor)-\(total - 1)"
        } else {
            rangeHeader = "bytes=\(cursor)-"
        }

        var req = URLRequest(url: withLock { resolvedURL } ?? originalURL)
        for (f, v) in config.headers { req.setValue(v, forHTTPHeaderField: f) }
        if supportsByteRanges { req.setValue(rangeHeader, forHTTPHeaderField: "Range") }

        let (bytes, response) = try await session.bytes(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if StreamReconnectPolicy.isTransient(statusCode: http.statusCode) {
            throw TransientStatusError()
        }
        let knownTotal = await store.totalBytes(for: cacheKey) ?? total
        let decision = RemoteStreamingResponsePolicy.dataResponse(
            statusCode: http.statusCode,
            contentRange: http.value(forHTTPHeaderField: "Content-Range"),
            expectedContentLength: http.expectedContentLength,
            cursor: cursor,
            knownTotalBytes: knownTotal
        )
        var chunkedFullStream = false
        switch decision {
        case .ranged:
            break
        case .fullBody(let fullTotal):
            withLock { resolvedSupportsByteRanges = false }
            await store.setContentLength(fullTotal, for: cacheKey)
        case .none:
            // Chunked / no-Content-Length 200: the origin gave us neither a
            // `Content-Range` nor a usable length. Stream the whole body to
            // EOF and satisfy the request from the buffer instead of
            // throwing `.badServerResponse` (silent playback death).
            guard http.statusCode == 200, cursor == 0 else { throw URLError(.badServerResponse) }
            withLock { resolvedSupportsByteRanges = false }
            chunkedFullStream = true
            endRequested = Int64.max
        }

        var buf: [UInt8] = []
        buf.reserveCapacity(config.chunkSize)
        var written = ByteRangeMap()

        func flush() {
            guard !buf.isEmpty else { return }
            withLock { hasReceivedBytes = true }
            let chunk = Data(buf)
            // Only bytes that reached the disk may be recorded as cached. A full
            // disk or a loader that was shut down still plays, but recording
            // them would leave a hole that later plays back as damaged audio.
            if writeFile(fileURL, offset: cursor, data: chunk, generation: generation) {
                written.insert(cursor..<(cursor + Int64(chunk.count)))
            }
            if cursor < endRequested {
                let usable = min(Int64(chunk.count), endRequested - cursor)
                if usable > 0 { dr.serveRespond(with: chunk.prefix(Int(usable))) }
            }
            cursor += Int64(chunk.count)
            buf.removeAll(keepingCapacity: true)
        }

        var failure: (any Error)?
        do {
            for try await byte in bytes {
                buf.append(byte)
                if buf.count >= config.chunkSize {
                    try Task.checkCancellation()
                    flush()
                }
            }
        } catch {
            failure = error
        }
        if !Task.isCancelled { flush() }

        for range in written.ranges {
            await store.recordWrite(range: range, for: cacheKey, generation: generation)
        }
        if let failure { throw failure }
        try Task.checkCancellation()
        if chunkedFullStream, cursor > 0, written.covers(total: cursor) {
            // The body is now fully buffered on disk; pin the real length so
            // the entry reads back as complete for offline replay.
            await store.setContentLength(cursor, for: cacheKey)
            await store.recordWrite(range: 0..<cursor, for: cacheKey, generation: generation)
        }
        return chunkedFullStream
    }

    // MARK: - Reconnecting

    private struct TransientStatusError: Error {}

    /// Waits out the next reconnect delay. Returns false when `error` is not a
    /// connection problem or the delays are used up, and throws if cancelled.
    private func waitToReconnect(after error: any Error, failures: Int) async throws -> Bool {
        try Task.checkCancellation()
        guard error is TransientStatusError || StreamReconnectPolicy.isTransient(error),
              let delay = StreamReconnectPolicy.delay(
                afterFailures: failures, delays: config.reconnectDelays,
                hasReceivedBytes: withLock { hasReceivedBytes })
        else { return false }
        // The mirror a redirect chose may be what failed; ask the origin again.
        withLock { resolvedURL = nil }
        try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        return true
    }

    // MARK: - Sparse file IO

    private func readFile(_ url: URL, offset: Int64, length: Int64) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        try? handle.seek(toOffset: UInt64(offset))
        return try? handle.read(upToCount: Int(length))
    }

    /// Internal rather than private so the shutdown contract is testable.
    /// Holds `stateLock` for the whole write so `shutdown()` cannot close the
    /// handle mid-write, and refuses to run at all once shut down — otherwise
    /// a late flush would either reopen the file or raise
    /// `NSFileHandleOperationException` on the closed handle.
    /// Returns whether the bytes are on disk.
    @discardableResult
    func writeFile(_ url: URL, offset: Int64, data: Data, generation: Int = 0) -> Bool {
        guard !data.isEmpty else { return false }
        stateLock.lock()
        defer { stateLock.unlock() }
        guard !didShutdown, generation >= fileHandleGeneration else { return false }
        if generation > fileHandleGeneration {
            try? fileHandle?.close()
            fileHandle = nil
            fileHandleGeneration = generation
        }
        if fileHandle == nil { fileHandle = try? FileHandle(forWritingTo: url) }
        guard let handle = fileHandle else { return false }
        do {
            try handle.seek(toOffset: UInt64(offset))
            try handle.write(contentsOf: data)
            return true
        } catch {
            return false
        }
    }
}

private final class LoadingRequestBox: @unchecked Sendable {
    let value: AVAssetResourceLoadingRequest
    init(_ value: AVAssetResourceLoadingRequest) { self.value = value }
}

/// The subset of `AVAssetResourceLoadingDataRequest` the progressive serve loop
/// needs. Abstracted so the loop is drivable from tests without fabricating an
/// `AVAssetResourceLoadingRequest` (which has no public initializer).
protocol ResourceServeSink: AnyObject {
    var serveCurrentOffset: Int64 { get }
    var serveRequestedLength: Int { get }
    var serveRequestsAllDataToEnd: Bool { get }
    func serveRespond(with data: Data)
}

extension AVAssetResourceLoadingDataRequest: ResourceServeSink {
    var serveCurrentOffset: Int64 { currentOffset }
    var serveRequestedLength: Int { requestedLength }
    var serveRequestsAllDataToEnd: Bool { requestsAllDataToEndOfResource }
    func serveRespond(with data: Data) { respond(with: data) }
}

extension CachingResourceLoader {
    /// Test seam: the post-redirect URL the loader resolved on the first response.
    var resolvedNetworkURL: URL? { withLock { resolvedURL } }
    /// Test seam: whether the loader currently believes the origin honors ranges.
    var believesByteRangesSupported: Bool { supportsByteRanges }
    /// Test seam: run the content-length probe.
    func resolveLength() async throws -> Int64 { try await ensureResolvedLength() }
}
#endif
