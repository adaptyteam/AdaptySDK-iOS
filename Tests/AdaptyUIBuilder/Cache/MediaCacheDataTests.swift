//
//  MediaCacheDataTests.swift
//  AdaptyTests
//

@testable import AdaptyUIBuilder
import Foundation
import SwiftUI
import Testing

/// Answers requests when told to, and counts them.
private final class DataStub: URLProtocol, @unchecked Sendable {
    struct Answer {
        var status = 200
        var body = Data()
        var error: URLError?
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var answers: [URL: Answer] = [:]
    private nonisolated(unsafe) static var counts: [URL: Int] = [:]
    private nonisolated(unsafe) static var waiting: [URL: [DataStub]] = [:]

    static func count(_ url: URL) -> Int { lock.withLock { counts[url] ?? 0 } }

    /// Answers the requests already waiting and every later one.
    static func answer(_ url: URL, _ answer: Answer) {
        let pending = lock.withLock {
            answers[url] = answer
            return waiting.removeValue(forKey: url) ?? []
        }
        pending.forEach { $0.finish(answer) }
    }

    static func reached(_ url: URL, count: Int = 1) async throws {
        for _ in 0 ..< 500 where self.count(url) < count {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(self.count(url) == count)
    }

    override class func canInit(with _: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let answer: Answer? = Self.lock.withLock {
            Self.counts[url, default: 0] += 1
            if let answer = Self.answers[url] { return answer }
            Self.waiting[url, default: []].append(self)
            return nil
        }
        if let answer { finish(answer) }
    }

    private func finish(_ answer: Answer) {
        if let error = answer.error {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil, headerFields: nil)
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: answer.body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite(
    "AdaptyUIBuilder Tests",
    .component("AdaptyUIBuilder"),
    .epic("Custom Element"),
    .feature("Data Asset Bytes"),
    .risk(.critical),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic),
    .serialized
)
@MainActor
struct MediaCacheDataTests {
    private let bytes = Data([0, 0xFF, 1]) + Data(#"{"v":"5.7.4"}"#.utf8)

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DataStub.self]
        MediaCache.dataSession = URLSession(configuration: configuration)
    }

    private func url() throws -> URL {
        try #require(URL(string: "https://stub.adapty.test/\(UUID().uuidString).json"))
    }

    private func onDisk(_ url: URL) -> Data? {
        try? MediaCache.cache.diskStorage.value(forKey: MediaCache.dataKey(url))
    }

    private func forget(_ url: URL) {
        try? MediaCache.cache.diskStorage.remove(forKey: MediaCache.dataKey(url))
    }

    @Test("Loaded bytes are kept as they are and served without the network")
    func diskHit() async throws {
        let url = try url()
        defer { forget(url) }
        DataStub.answer(url, .init(body: bytes))

        #expect(try await AdaptyUIBuilder.fetchData(url) == bytes)
        #expect(onDisk(url) == bytes)
        #expect(try await AdaptyUIBuilder.fetchData(url) == bytes)
        #expect(DataStub.count(url) == 1)
        // A new cache over the same folder is what the next launch sees.
        #expect(try ImageCache(name: "Adapty").diskStorage.value(forKey: MediaCache.dataKey(url)) == bytes)
    }

    @Test("Bytes and an image of the same url do not replace each other")
    func separateFromImages() async throws {
        let url = try url()
        defer { forget(url) }
        DataStub.answer(url, .init(body: bytes))
        _ = try await AdaptyUIBuilder.fetchData(url)

        #expect(try MediaCache.cache.diskStorage.value(forKey: url.cacheKey) == nil)
    }

    @Test("The preload and every reader share one download")
    func sharedDownload() async throws {
        let url = try url()
        defer { forget(url) }
        MediaCache.storeData(url)
        try await DataStub.reached(url)
        let readers = (0 ..< 5).map { _ in Task { try await AdaptyUIBuilder.fetchData(url) } }
        await Task.yield()

        DataStub.answer(url, .init(body: bytes))
        for reader in readers { #expect(try await reader.value == bytes) }
        #expect(DataStub.count(url) == 1)
    }

    @Test("A failure is reported and the next request tries again", arguments: [404, nil])
    func retryAfterFailure(status: Int?) async throws {
        let url = try url()
        defer { forget(url) }
        DataStub.answer(url, status.map { .init(status: $0, body: Data("not found".utf8)) } ?? .init(error: URLError(.networkConnectionLost)))
        await #expect(throws: URLError.self) { try await AdaptyUIBuilder.fetchData(url) }
        #expect(onDisk(url) == nil)

        DataStub.answer(url, .init(body: bytes))
        #expect(try await AdaptyUIBuilder.fetchData(url) == bytes)
        #expect(DataStub.count(url) == 2)
    }

    @Test("Cancelling a reader leaves the download running")
    func cancelledReader() async throws {
        let url = try url()
        defer { forget(url) }
        let cancelled = Task { try await AdaptyUIBuilder.fetchData(url) }
        try await DataStub.reached(url)
        cancelled.cancel()
        let other = Task { try await AdaptyUIBuilder.fetchData(url) }

        DataStub.answer(url, .init(body: bytes))
        #expect(try await other.value == bytes)
        #expect(onDisk(url) == bytes)
        #expect(DataStub.count(url) == 1)
    }

    @Test("Clearing the media cache removes the bytes")
    func clear() async throws {
        let url = try url()
        defer { forget(url) }
        DataStub.answer(url, .init(body: bytes))
        _ = try await AdaptyUIBuilder.fetchData(url)

        await AdaptyUIBuilder.clearMediaCache()
        #expect(onDisk(url) == nil)
        _ = try await AdaptyUIBuilder.fetchData(url)
        #expect(DataStub.count(url) == 2)
    }

    @Test("A local file is read in place, so its new content is seen")
    func localFile() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try bytes.write(to: file)
        #expect(try await AdaptyUIBuilder.fetchData(file) == bytes)
        try Data([7]).write(to: file)
        #expect(try await AdaptyUIBuilder.fetchData(file) == Data([7]))
        #expect(onDisk(file) == nil)
    }

    #if canImport(UIKit)
    @Test("The policy decides what is loaded in advance, not what can be fetched")
    func policies() async throws {
        let resolver: [String: AdaptyUICustomElementBuilder] = ["stub": .init { _, _, _ in EmptyView() }]
        let addon = StubAddon(
            elements: [.init(type: "stub", resolver: resolver)],
            formats: [.init(id: "sdk", caching: .sdk), .init(id: "addon", caching: .addon), .init(id: "none", caching: .none)]
        )
        let registry = AdaptyUIAddonsRegistry()
        try registry.install(addon)

        var urls: [String: URL] = [:]
        for format in ["sdk", "addon", "none", "unknown", "app"] { urls[format] = try url() }
        defer { urls.values.forEach(forget) }
        urls.values.forEach { DataStub.answer($0, .init(body: bytes)) }

        registry.preload(urls.map { format, url in
            .init(customType: format == "app" ? "app_type" : "stub", customId: "id_\(format)", key: "file", asset: .init(format: format, url: url))
        })
        let appURL = try #require(urls["app"]), sdkURL = try #require(urls["sdk"])
        try await DataStub.reached(appURL)
        try await DataStub.reached(sdkURL)
        for _ in 0 ..< 500 where addon.preloaded.isEmpty { try await Task.sleep(for: .milliseconds(10)) }

        let preloaded = try #require(addon.preloaded.first)
        #expect(addon.preloaded.count == 1)
        #expect(preloaded.map(\.customId) == ["id_addon"])
        #expect(preloaded.first?.customType == "stub")
        #expect(preloaded.first?.key == "file")
        #expect(preloaded.first?.asset.url == urls["addon"])
        for format in ["addon", "none", "unknown"] {
            let url = try #require(urls[format])
            #expect(DataStub.count(url) == 0, "\(format)")
            #expect(try await AdaptyUIBuilder.fetchData(url) == bytes)
            #expect(onDisk(url) == bytes)
        }
    }

    @Test("A schema with a data asset starts the download without being waited for")
    func preloadFromSchema() async throws {
        let url = try url()
        defer { forget(url) }
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "assets": [{ "type": "data", "id": "file", "format": "any", "url": "\(url.absoluteString)" }],
              "screens": { "main": { "content": {
                "type": "custom", "custom_id": "a", "custom_type": "app_type", "assets": { "file": "file" }
              } } }
            }
            """,
            configuration: .init(device: .phone)
        )
        AdaptyUIBuilder.ImageUrlPrefetcher.shared.initialize()
        // The observer is registered asynchronously.
        for _ in 0 ..< 100 where DataStub.count(url) == 0 {
            AdaptyUIBuilder.sendImageUrlsToObserver(schema, forLocaleId: "en")
            try await Task.sleep(for: .milliseconds(20))
        }
        // Reached while the answer is still held back: nobody waited for it.
        try await DataStub.reached(url)
        DataStub.answer(url, .init(body: bytes))
        #expect(try await AdaptyUIBuilder.fetchData(url) == bytes)
    }
    #endif
}

#if canImport(UIKit)

@MainActor
private final class StubAddon: AdaptyUIAddon {
    let elements: [AdaptyUIAddonCustomElementInfo]
    let formats: [AdaptyUIAddonDataAssetInfo]
    var preloaded: [[AdaptyUIAddonDataAsset]] = []

    init(elements: [AdaptyUIAddonCustomElementInfo], formats: [AdaptyUIAddonDataAssetInfo]) {
        self.elements = elements
        self.formats = formats
    }

    func supportedCustomElements() -> [AdaptyUIAddonCustomElementInfo] { elements }
    func supportedDataAssets() -> [AdaptyUIAddonDataAssetInfo] { formats }
    func preloadDataAssets(_ assets: [AdaptyUIAddonDataAsset]) async { preloaded.append(assets) }
}
#endif
