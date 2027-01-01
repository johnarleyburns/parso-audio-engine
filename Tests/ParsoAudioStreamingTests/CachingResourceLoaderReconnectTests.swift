#if !os(watchOS)
import Foundation
import Testing
@testable import ParsoAudioStreaming

private final class CollectingSink: ResourceServeSink, @unchecked Sendable {
    let serveCurrentOffset: Int64
    let serveRequestedLength: Int = 0
    let serveRequestsAllDataToEnd = true
    private let lock = NSLock()
    private var bytes = Data()
    var received: Data { lock.withLock { bytes } }

    init(offset: Int64 = 0) { serveCurrentOffset = offset }
    func serveRespond(with data: Data) { lock.withLock { bytes.append(data) } }
}

/// Serves byte ranges of one blob, following a script of per-request outcomes.
/// Requests past the end of the script succeed.
private final class FlakyServerProtocol: URLProtocol {
    enum Step: Sendable {
        /// Send this many bytes of the requested range, then drop.
        case dropAfter(Int)
        /// Send this many bytes, then end the body as if it were complete.
        case endEarlyAfter(Int)
        case fail(URLError.Code)
        case status(Int)
    }
    struct State: Sendable {
        var blob = Data()
        var script: [Step] = []
        var rangeStarts: [Int] = []
    }
    nonisolated(unsafe) private static var state = State()
    private static let lock = NSLock()

    static func reset(blob: Data, script: [Step]) {
        lock.withLock { state = State(blob: blob, script: script) }
    }
    static var rangeStarts: [Int] { lock.withLock { state.rangeStarts } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let spec = request.value(forHTTPHeaderField: "Range")?.split(separator: "=").last ?? "0-"
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false)
        let lower = Int(parts.first ?? "") ?? 0
        let (blob, step): (Data, Step?) = Self.lock.withLock {
            Self.state.rangeStarts.append(lower)
            return (Self.state.blob, Self.state.script.isEmpty ? nil : Self.state.script.removeFirst())
        }
        let upper = min((parts.count > 1 ? Int(parts[1]) : nil) ?? blob.count - 1, blob.count - 1)

        if case .fail(let code) = step {
            client?.urlProtocol(self, didFailWithError: URLError(code))
            return
        }
        if case .status(let status) = step {
            respond(status: status, headers: ["Content-Length": "0"])
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let body = blob.subdata(in: lower..<(upper + 1))
        respond(status: 206, headers: [
            "Content-Type": "audio/mpeg",
            "Content-Range": "bytes \(lower)-\(upper)/\(blob.count)",
        ])
        switch step {
        case .dropAfter(let count):
            client?.urlProtocol(self, didLoad: body.prefix(count))
            // Let the bytes reach the reader first, as on a real connection.
            Thread.sleep(forTimeInterval: 0.1)
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
        case .endEarlyAfter(let count):
            client?.urlProtocol(self, didLoad: body.prefix(count))
            client?.urlProtocolDidFinishLoading(self)
        default:
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    private func respond(status: Int, headers: [String: String]) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status,
                                       httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    }
}

@Suite("CachingResourceLoader — reconnecting and cache integrity", .serialized)
struct CachingResourceLoaderReconnectTests {
    private let blob = Data((0..<20_000).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 / 251) })

    private func makeStore() -> SparseCacheStore {
        let base = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("CRLReconnect-\(UUID().uuidString)", isDirectory: true)
        return SparseCacheStore(evictableRoot: base.appendingPathComponent("e"),
                                durableRoot: base.appendingPathComponent("d"))
    }

    private func makeLoader(_ store: SparseCacheStore,
                            delays: [TimeInterval] = [0, 0, 0]) -> CachingResourceLoader {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [FlakyServerProtocol.self]
        return CachingResourceLoader(
            originalURL: URL(string: "https://cdn.example.com/audio/flaky.mp3")!,
            store: store,
            config: .init(scheme: "pae-cache", chunkSize: 1024, reconnectDelays: delays),
            session: URLSession(configuration: cfg))
    }

    @Test("a dropped connection continues from the last byte received")
    func dropContinues() async throws {
        FlakyServerProtocol.reset(blob: blob, script: [.dropAfter(5_000), .dropAfter(3_000)])
        let store = makeStore()
        let loader = makeLoader(store)
        let sink = CollectingSink()
        try await loader.serve(sink, total: Int64(blob.count))

        #expect(sink.received == blob)
        #expect(FlakyServerProtocol.rangeStarts.count == 3)
        #expect(await store.cachedContiguousBytes(for: loader.cacheKey, from: 0) == Int64(blob.count))
        #expect(try Data(contentsOf: await store.fileURL(for: loader.cacheKey)) == blob)
    }

    @Test("a body that ends early without an error is treated as a drop")
    func earlyEndContinues() async throws {
        FlakyServerProtocol.reset(blob: blob, script: [.endEarlyAfter(4_096)])
        let sink = CollectingSink()
        try await makeLoader(makeStore()).serve(sink, total: Int64(blob.count))
        #expect(sink.received == blob)
        #expect(FlakyServerProtocol.rangeStarts == [0, 4_096])
    }

    @Test("each outage gets the full set of attempts once bytes have arrived")
    func progressRenewsAttempts() async throws {
        FlakyServerProtocol.reset(blob: blob, script: [
            .dropAfter(2_048), .fail(.timedOut), .status(503), .fail(.notConnectedToInternet),
            .dropAfter(2_048), .fail(.timedOut), .fail(.timedOut),
        ])
        let sink = CollectingSink()
        try await makeLoader(makeStore(), delays: [0, 0, 0, 0]).serve(sink, total: Int64(blob.count))
        #expect(sink.received == blob)
    }

    @Test("when the connection stays down the request fails but keeps what arrived")
    func givesUpAndKeepsBytes() async throws {
        FlakyServerProtocol.reset(blob: blob, script:
            [.dropAfter(6_144)] + Array(repeating: .fail(.notConnectedToInternet), count: 20))
        let store = makeStore()
        let loader = makeLoader(store)
        await #expect(throws: URLError.self) {
            try await loader.serve(CollectingSink(), total: Int64(blob.count))
        }
        #expect(FlakyServerProtocol.rangeStarts.count == 4)
        #expect(await store.cachedContiguousBytes(for: loader.cacheKey, from: 0) >= 5_120)
    }

    @Test("with nothing received yet, only two quick attempts are made")
    func offlineStartFailsFast() async {
        FlakyServerProtocol.reset(blob: blob, script: Array(repeating: .fail(.notConnectedToInternet), count: 20))
        let loader = makeLoader(makeStore(), delays: [0, 0, 0, 0, 0])
        await #expect(throws: URLError.self) { _ = try await loader.resolveLength() }
        #expect(FlakyServerProtocol.rangeStarts.count == 3)
    }

    @Test("a missing file is not retried")
    func notFoundIsFinal() async {
        FlakyServerProtocol.reset(blob: blob, script: [.status(404)])
        await #expect(throws: URLError.self) {
            try await makeLoader(makeStore()).serve(CollectingSink(), total: Int64(blob.count))
        }
        #expect(FlakyServerProtocol.rangeStarts.count == 1)
    }

    @Test("overlapping downloads after a seek leave an intact file")
    func overlappingServesKeepFileIntact() async throws {
        let big = Data((0..<600_000).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 / 251) })
        for _ in 0..<5 {
            FlakyServerProtocol.reset(blob: big, script: [])
            let store = makeStore()
            let loader = makeLoader(store)
            try await withThrowingTaskGroup(of: Void.self) { group in
                for start in [0, 100_000, 250_000, 400_000] {
                    group.addTask {
                        try await loader.serve(CollectingSink(offset: Int64(start)), total: Int64(big.count))
                    }
                }
                try await group.waitForAll()
            }
            #expect(try Data(contentsOf: await store.fileURL(for: loader.cacheKey)) == big)
        }
    }

    @Test("bytes that never reached the disk are not recorded as cached")
    func unwrittenBytesAreNotRecorded() async throws {
        FlakyServerProtocol.reset(blob: blob, script: [])
        let store = makeStore()
        let loader = makeLoader(store)
        // A directory in the blob's place makes every write fail.
        try FileManager.default.createDirectory(
            at: await store.fileURL(for: loader.cacheKey), withIntermediateDirectories: true)
        let sink = CollectingSink()
        try await loader.serve(sink, total: Int64(blob.count))
        #expect(sink.received == blob)
        #expect(await store.rangeMap(for: loader.cacheKey).totalBytes() == 0)
    }

    @Test("a discarded entry is fetched again, and old downloads cannot refill its record")
    func discardedEntryIsFetchedAgain() async throws {
        FlakyServerProtocol.reset(blob: blob, script: [])
        let store = makeStore()
        let loader = makeLoader(store)
        try await loader.serve(CollectingSink(), total: Int64(blob.count))
        let before = await store.generation(for: loader.cacheKey)

        #expect(await store.discardStreamedCopy(for: loader.cacheKey))
        await store.recordWrite(range: 0..<10_000, for: loader.cacheKey, generation: before)
        #expect(await store.rangeMap(for: loader.cacheKey).totalBytes() == 0)

        let sink = CollectingSink()
        try await loader.serve(sink, total: Int64(blob.count))
        #expect(sink.received == blob)
        #expect(try Data(contentsOf: await store.fileURL(for: loader.cacheKey)) == blob)

        await store.setDurable(true, for: loader.cacheKey)
        #expect(await store.discardStreamedCopy(for: loader.cacheKey) == false)
        #expect(await store.cachedContiguousBytes(for: loader.cacheKey, from: 0) == Int64(blob.count))
    }
}
#endif
