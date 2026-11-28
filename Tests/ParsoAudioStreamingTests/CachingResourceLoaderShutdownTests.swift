#if !os(watchOS)
import Foundation
import Testing
@testable import ParsoAudioStreaming

/// `serve` only needs a target to hand bytes to; these tests assert on the
/// cache file, because that is where the closed-handle crash happened.
private final class NullServeSink: ResourceServeSink, @unchecked Sendable {
    let serveCurrentOffset: Int64 = 0
    let serveRequestedLength: Int = 0
    let serveRequestsAllDataToEnd: Bool = true
    func serveRespond(with data: Data) {}
}

/// Delivers a body in two gated halves so a test can shut the loader down
/// between them. This reproduces the remote-sparse-indexing crash: the index
/// worker finished its work unit and shut the loader down while a resource
/// request was still being served.
private final class GatedBodyProtocol: URLProtocol {
    nonisolated(unsafe) static var firstPart = Data()
    nonisolated(unsafe) static var lastPart = Data()
    nonisolated(unsafe) static var firstPartSent = DispatchSemaphore(value: 0)
    nonisolated(unsafe) static var releaseLastPart = DispatchSemaphore(value: 0)

    static func reset(first: Data, last: Data) {
        firstPart = first
        lastPart = last
        firstPartSent = DispatchSemaphore(value: 0)
        releaseLastPart = DispatchSemaphore(value: 0)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { Self.releaseLastPart.signal() }

    /// `DispatchSemaphore.wait` is `noasync`; the async test blocks on the
    /// gated body through this synchronous wrapper.
    static func waitForFirstPart() -> DispatchTimeoutResult {
        firstPartSent.wait(timeout: .now() + 10)
    }

    override func startLoading() {
        let total = Self.firstPart.count + Self.lastPart.count
        let headers = [
            "Content-Type": "audio/mpeg",
            "Content-Range": "bytes 0-\(total - 1)/\(total)",
            "Content-Length": "\(total)",
        ]
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 206, httpVersion: "HTTP/1.1",
            headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !Self.firstPart.isEmpty {
            client?.urlProtocol(self, didLoad: Self.firstPart)
            Self.firstPartSent.signal()
        }
        _ = Self.releaseLastPart.wait(timeout: .now() + 10)
        if !Self.lastPart.isEmpty { client?.urlProtocol(self, didLoad: Self.lastPart) }
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// A shut-down loader must stop touching its cache file. Closing the write
/// handle while an in-flight `serve` flush still held it made Foundation raise
/// an Objective-C exception (NSFileHandleOperationException), which aborts the
/// process and cannot be caught by `try?`.
@Suite("CachingResourceLoader — shutdown is final for the write handle", .serialized)
struct CachingResourceLoaderShutdownTests {
    private func makeStore() -> SparseCacheStore {
        let base = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("CRLShutdown-\(UUID().uuidString)", isDirectory: true)
        return SparseCacheStore(evictableRoot: base.appendingPathComponent("e"),
                                durableRoot: base.appendingPathComponent("d"))
    }

    private func makeLoader(store: SparseCacheStore, session: URLSession) -> CachingResourceLoader {
        CachingResourceLoader(
            originalURL: URL(string: "https://cdn.example.com/audio/shutdown.mp3")!,
            store: store,
            config: .init(scheme: "pae-cache", chunkSize: 1024),
            session: session)
    }

    private func gatedSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [GatedBodyProtocol.self]
        return URLSession(configuration: cfg)
    }

    @Test("a write after shutdown is ignored instead of reopening the cache file")
    func writeAfterShutdownIsIgnored() throws {
        let loader = makeLoader(store: makeStore(), session: .shared)
        let file = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("crl-shutdown-\(UUID().uuidString).bin")
        try Data("before".utf8).write(to: file)

        // Baseline: before shutdown the handle is live and writes land.
        loader.writeFile(file, offset: 0, data: Data("during".utf8))
        #expect(try Data(contentsOf: file) == Data("during".utf8))

        loader.shutdown()

        loader.writeFile(file, offset: 0, data: Data("after".utf8))
        #expect(try Data(contentsOf: file) == Data("during".utf8),
                "a shut-down loader must not reopen and write the cache file")
    }

    @Test("a serve flush that lands after shutdown cannot write through the closed handle")
    func flushAfterShutdownDoesNotWrite() async throws {
        let store = makeStore()
        let loader = makeLoader(store: store, session: gatedSession())

        let first = Data((0..<10).map { UInt8($0) })
        let last = Data((10..<20).map { UInt8($0) })
        GatedBodyProtocol.reset(first: first, last: last)
        defer { GatedBodyProtocol.releaseLastPart.signal() }

        let serving = Task { try await loader.serve(NullServeSink(), total: Int64(first.count + last.count)) }
        #expect(GatedBodyProtocol.waitForFirstPart() == .success,
                "the first half must be in flight before shutdown")

        // The work unit ends here: same order as `Session.shutdown()`.
        loader.shutdown()
        GatedBodyProtocol.releaseLastPart.signal()
        _ = try? await serving.value

        let file = await store.fileURL(for: loader.cacheKey)
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        #expect(size == 0, "shutdown must prevent the trailing flush from writing")
    }
}
#endif
