//
//  AnimatedImageTests.swift
//  AdaptyTests
//
//  POC: animated WebP / GIF playback by `playback` of the image element.
//

#if canImport(UIKit)

@testable import AdaptyUIBuilder
import Foundation
import SwiftUI
import Testing
import UIKit

@Suite(
    "AdaptyUIBuilder Tests",
    .component("AdaptyUIBuilder"),
    .epic("Images"),
    .feature("Animated WebP"),
    .risk(.normal),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic),
    // Frame timing is advanced per display-link tick; parallel UI tests on the main thread drop ticks.
    .serialized
)
@MainActor
struct AnimatedImageTests {
    /// 40x20, 3 lossless frames: red 100 ms, green 200 ms, blue 50 ms, infinite loop in the file.
    private static let animatedWebP = Data(base64Encoded: """
    UklGRrQAAABXRUJQVlA4WAoAAAACAAAAJwAAEwAAQU5JTQYAAAD/////AABBTk1GKAAAAAAAAAAAACcAABMAAGQAAAJWUDhMDwAAAC8nwAQABxDlj/4HIqL/AQBBTk1GKAAAAAAAAAAAACcAABMAAMgAAABWUDhMDwAAAC8nwAQAB9C/iP4HIqL/AQBBTk1GKAAAAAAAAAAAACcAABMAADIAAABWUDhMDwAAAC8nwAQABxDR/v4HIqL/AQA=
    """)!

    /// 40x20, single red frame.
    private static let staticWebP = Data(base64Encoded: "UklGRhwAAABXRUJQVlA4TA8AAAAvJ8AEAAcQ5Y/+ByKi/wEA")!

    // MARK: - Decoding the file

    @Test("Animated WebP decodes to its first frame with a frame source attached")
    func decodesAnimatedWebP() throws {
        let image = try #require(UIImage.adaptyImage(data: Self.animatedWebP))
        let source = try #require(image.kf.imageSource)

        #expect(image.adaptyIsAnimated)
        #expect(image.size == CGSize(width: 40, height: 20))
        #expect(image.kf.imageFrameCount == 3)
        #expect((0 ..< 3).map { (GIFAnimatedImage.getFrameDuration(from: source, at: $0) * 1000).rounded() } == [100, 200, 50])
    }

    @Test("Static WebP stays a plain image")
    func staticWebPHasNoAnimation() throws {
        let image = try #require(UIImage.adaptyImage(data: Self.staticWebP))
        #expect(!image.adaptyIsAnimated)
        #expect(image.kf.frameSource == nil)
    }

    @Test("Only WebP with the animation flag is sniffed as animated")
    func sniffsAnimatedWebP() {
        #expect(Self.animatedWebP.kf.isAnimatedWebP)
        #expect(!Self.staticWebP.kf.isAnimatedWebP)
        #expect(!Data([0x52, 0x49, 0x46, 0x46]).kf.isAnimatedWebP)
    }

    @Test("Disk cache stores the original animated bytes, not a PNG of the first frame")
    func cacheSerializerKeepsOriginalBytes() throws {
        let image = try #require(UIImage.adaptyImage(data: Self.animatedWebP))
        let serializer = DefaultCacheSerializer.default

        #expect(serializer.data(with: image, original: Self.animatedWebP) == Self.animatedWebP)
        #expect(serializer.data(with: image, original: nil) == Self.animatedWebP)

        let plain = try #require(UIImage.adaptyImage(data: Self.staticWebP))
        #expect(serializer.data(with: plain, original: Self.staticWebP) != Self.staticWebP)
    }

    @Test("Background decoding keeps a lazy animated image intact")
    func decodedKeepsFrameSource() throws {
        let image = try #require(UIImage.adaptyImage(data: Self.animatedWebP))
        #expect(image.kf.decoded(scale: 1) === image)
    }

    @Test("Memory cost of a lazy animated image includes its encoded bytes")
    func costIncludesEncodedData() throws {
        let animated = try #require(UIImage.adaptyImage(data: Self.animatedWebP))
        let plain = try #require(UIImage.adaptyImage(data: Self.staticWebP))
        #expect(animated.kf.cost == plain.kf.cost + Self.animatedWebP.count)
    }

    // MARK: - Playback

    @Test("loop_count 1 plays every frame once and stays on the last one")
    func playsOnceAndStopsOnLastFrame() async throws {
        let (view, window) = try Self.makePlayer(playback: .init(startDelay: 0, loopDelay: 0, rawLoopCount: 1))
        defer { window.isHidden = true }

        let order = try await Self.frameOrder(view, until: { _ in view.animator?.isFinished == true })
        #expect(order == [0, 1, 2])
        #expect(view.animator?.currentFrameIndex == 2)
        #expect(view.animator?.isFinished == true)
        // The display link stops on the tick after the last frame.
        try await Self.waitUntil { !view.isAnimating }
        #expect(!view.isAnimating)
    }

    @Test("Without loop_count the animation repeats")
    func repeatsForever() async throws {
        let (view, window) = try Self.makePlayer(playback: .init(startDelay: 0, loopDelay: 0, rawLoopCount: 0))
        defer { window.isHidden = true }

        let order = try await Self.frameOrder(view, until: { $0.count >= 6 })
        #expect(order.starts(with: [0, 1, 2, 0, 1, 2]))
        #expect(view.isAnimating)
    }

    @Test("start_delay holds the first frame before playback starts")
    func startDelayHoldsFirstFrame() async throws {
        let (view, window) = try Self.makePlayer(playback: .init(startDelay: 0.4, loopDelay: 0, rawLoopCount: 0))
        defer { window.isHidden = true }

        try await Task.sleep(nanoseconds: 250_000_000)
        #expect(!view.isAnimating)
        #expect((view.animator?.currentFrameIndex ?? 0) == 0)

        try await Self.waitUntil { view.isAnimating }
        #expect(view.isAnimating)
    }

    @Test("loop_delay holds the last frame between loops")
    func loopDelayHoldsLastFrame() async throws {
        let (view, window) = try Self.makePlayer(playback: .init(startDelay: 0, loopDelay: 0.4, rawLoopCount: 0))
        defer { window.isHidden = true }

        // The last frame is 50 ms long; with loop_delay it stays about 450 ms.
        var arrivedAtLast: Date?
        var heldFor: TimeInterval?
        var previous = view.animator?.currentFrameIndex ?? 0
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, heldFor == nil {
            try await Task.sleep(nanoseconds: 5_000_000)
            let index = view.animator?.currentFrameIndex ?? 0
            if index != previous {
                if index == 2 { arrivedAtLast = Date() }
                if previous == 2, index == 0, let arrivedAtLast { heldFor = Date().timeIntervalSince(arrivedAtLast) }
                previous = index
            }
        }
        // Dropped display-link ticks can only make a frame longer, so only the lower bound is checked.
        let held = try #require(heldFor)
        #expect(held > 0.4)
    }

    @Test("Playback starts on screen and restarts from the first frame on every appearance")
    func restartsOnEveryAppearance() async throws {
        let (view, window) = try Self.makePlayer(
            playback: .init(startDelay: 0, loopDelay: 0, rawLoopCount: 1),
            frame: CGRect(x: 500, y: 0, width: 40, height: 20)
        )
        defer { window.isHidden = true }

        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(!view.isOnScreen)
        #expect(!view.isAnimating)

        view.frame.origin.x = 0
        let firstRun = try await Self.frameOrder(view, until: { _ in view.animator?.isFinished == true })
        #expect(firstRun == [0, 1, 2])
        #expect(view.animator?.isFinished == true)

        view.frame.origin.x = 500
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(!view.isOnScreen)

        view.frame.origin.x = 0
        try await Self.waitUntil { view.isOnScreen }
        #expect(view.isOnScreen)
        #expect(view.animator?.isFinished == false)
        let secondRun = try await Self.frameOrder(view, until: { _ in view.animator?.isFinished == true })
        #expect(secondRun.last == 2)
        #expect(secondRun.contains(1))
    }

    @Test("Playback waits for half of the image and stops only when none of it is on screen")
    func startsWhenHalfIsOnScreen() async throws {
        // The window is 100 wide, the image is 40.
        let (view, window) = try Self.makePlayer(
            playback: .init(startDelay: 0, loopDelay: 0, rawLoopCount: 0),
            frame: CGRect(x: 90, y: 0, width: 40, height: 20)
        )
        defer { window.isHidden = true }
        #expect(window.bounds.width == 100)

        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(!view.isAnimating)
        #expect((view.animator?.currentFrameIndex ?? 0) == 0)

        view.frame.origin.x = 80
        try await Self.waitUntil { view.isAnimating }
        #expect(view.isAnimating)
        let animator = try #require(view.animator)

        view.frame.origin.x = 90
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(view.isAnimating)
        #expect(view.animator === animator)

        view.frame.origin.x = 100
        try await Self.waitUntil { !view.isAnimating }
        #expect(!view.isAnimating)
    }

    @Test("tint fills the opaque part of every frame")
    func tintsFrames() async throws {
        let tint = UIColor(red: 1, green: 0, blue: 1, alpha: 1)
        let (view, window) = try Self.makePlayer(playback: .init(startDelay: 0, loopDelay: 0, rawLoopCount: 0), tint: tint)
        defer { window.isHidden = true }

        // Green (frame 1) and blue (frame 2) must render as the tint, never as their own colour.
        var samples: [UIColor] = []
        for _ in 0 ..< 8 {
            try await Task.sleep(nanoseconds: 60_000_000)
            view.layer.displayIfNeeded()
            samples.append(Self.centerPixel(of: view))
        }
        #expect(view.layer.contents == nil)
        for sample in samples {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            sample.getRed(&r, green: &g, blue: &b, alpha: &a)
            #expect(r > 0.9 && g < 0.1 && b > 0.9, "sampled \(sample)")
        }
    }

    // MARK: - SwiftUI

    @Test("Without playback an animated file renders as a static image")
    func noPlaybackIsStatic() async throws {
        let image = try #require(UIImage.adaptyImage(data: Self.animatedWebP))
        let staticHost = try await Self.host(AdaptyUIResizableImage(uiImage: image))
        #expect(!Self.containsAnimatedView(staticHost))

        let animatedHost = try await Self.host(
            AdaptyUIResizableImage(uiImage: image, playback: .init(startDelay: 0, loopDelay: 0, rawLoopCount: 0))
        )
        #expect(Self.containsAnimatedView(animatedHost))
    }

    @Test("RemoteImage plays after a download and from disk; without playback it stays static")
    func remoteImageFromNetworkAndDisk() async throws {
        let url = try Self.writeAnimatedFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let playback = VC.Playback(startDelay: 0, loopDelay: 0, rawLoopCount: 0)

        let first = try await Self.hostRemote(url: url, playback: playback)
        #expect(first.hit == MediaCacheHit.none)
        #expect(first.animated)

        // The second load must come from disk: the source file is gone and the memory cache is empty.
        try await Self.waitUntil { MediaCache.cache.imageCachedType(forKey: url.cacheKey) == .disk }
        try FileManager.default.removeItem(at: url)
        MediaCache.cache.clearMemoryCache()

        let second = try await Self.hostRemote(url: url, playback: playback)
        #expect(second.hit == .disk)
        #expect(second.animated)

        // The same cached file without playback stays static.
        MediaCache.cache.clearMemoryCache()
        let still = try await Self.hostRemote(url: url, playback: nil)
        #expect(still.hit == .disk)
        #expect(!still.animated)
    }

    @Test("A prefetched animated file plays from the cache")
    func prefetchCoversPlayback() async throws {
        // The prefetcher only downloads over HTTP: serve the file through a URLProtocol stub.
        let url = try #require(URL(string: "https://stub.adapty.test/anim-\(UUID().uuidString).webp"))
        StubURLProtocol.responses[url] = Self.animatedWebP
        let originalConfiguration = MediaCache.downloader.sessionConfiguration
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        MediaCache.downloader.sessionConfiguration = configuration
        defer {
            MediaCache.downloader.sessionConfiguration = originalConfiguration
            StubURLProtocol.responses[url] = nil
        }
        MediaCachePrefetcher().prefetch(urls: [url])
        try await Self.waitUntil { MediaCache.cache.imageCachedType(forKey: url.cacheKey).cached }
        #expect(MediaCache.cache.imageCachedType(forKey: url.cacheKey).cached)

        // Served from the cache: the stub no longer answers.
        StubURLProtocol.responses[url] = nil
        let result = try await Self.hostRemote(url: url, playback: .init(startDelay: 0, loopDelay: 0, rawLoopCount: 0))
        #expect(result.hit != MediaCacheHit.none)
        #expect(result.animated)
    }

    @Test("A hidden or transparent ancestor keeps playback off")
    func hiddenAncestor() async throws {
        let (view, window) = try Self.makePlayer(playback: .init(startDelay: 0, loopDelay: 0, rawLoopCount: 1))
        defer { window.isHidden = true }
        let container = UIView(frame: window.bounds)
        window.addSubview(container)
        container.addSubview(view)
        try await Self.waitUntil { view.isOnScreen }
        #expect(view.isOnScreen)

        container.isHidden = true
        try await Self.waitUntil { !view.isOnScreen }
        #expect(!view.isOnScreen)

        container.isHidden = false
        container.alpha = 0
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(!view.isOnScreen)

        container.alpha = 1
        try await Self.waitUntil { view.isOnScreen }
        #expect(view.isOnScreen)
    }

    @Test("SwiftUI opacity of a parent keeps playback off until it shows")
    func swiftUIOpacity() async throws {
        let image = try #require(UIImage.adaptyImage(data: Self.animatedWebP))
        let model = OpacityModel()
        let host = UIHostingController(rootView: OpacityHost(
            model: model,
            image: image,
            playback: .init(startDelay: 0, loopDelay: 0, rawLoopCount: 1)
        ))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(nanoseconds: 300_000_000)

        let view = try #require(Self.player(in: host.view))
        #expect(!view.isOnScreen)
        #expect(!view.isAnimating)

        model.opacity = 1
        try await Self.waitUntil { view.isOnScreen }
        #expect(view.isOnScreen)
        let run = try await Self.frameOrder(view, until: { _ in view.animator?.isFinished == true })
        #expect(run.first == 0)
    }

    @Test("One visibility poll for all players, stopped once none is in a window")
    func sharedPoller() throws {
        let (first, window) = try Self.makePlayer(playback: .init(startDelay: 0, loopDelay: 0, rawLoopCount: 1))
        let (second, otherWindow) = try Self.makePlayer(playback: .init(startDelay: 0, loopDelay: 0, rawLoopCount: 1))
        defer {
            window.isHidden = true
            otherWindow.isHidden = true
        }
        #expect(VisibilityPoller.shared.contains(first))
        #expect(VisibilityPoller.shared.contains(second))
        first.removeFromSuperview()
        #expect(!VisibilityPoller.shared.contains(first))
        #expect(VisibilityPoller.shared.contains(second))

        // The shared poller also serves the views of other suites, so its link is checked on a separate one.
        let poller = VisibilityPoller()
        poller.add(first)
        poller.add(second)
        #expect(poller.isPolling)
        poller.remove(first)
        #expect(poller.isPolling)
        poller.remove(second)
        #expect(!poller.isPolling)
    }

    @Test("A frame missing from the buffer keeps the shown frame, not frame 0")
    func missingFrameKeepsShownFrame() async throws {
        let (view, window) = try Self.makePlayer(playback: .init(startDelay: 0, loopDelay: 0, rawLoopCount: 1))
        defer { window.isHidden = true }
        _ = try await Self.frameOrder(view, until: { _ in view.animator?.isFinished == true })
        #expect(Self.centerPixel(of: view).isBlue)

        view.purgeFrames(keepCurrentFrame: false)
        try await Self.waitUntil { view.animator?.currentFrameImage == nil }
        #expect(view.animator?.currentFrameImage == nil)
        view.layer.setNeedsDisplay()
        view.layer.displayIfNeeded()
        #expect(Self.centerPixel(of: view).isBlue)
    }

    @Test("A theme change on a stopped tinted animation keeps the tint", arguments: [false, true])
    func themeChangeKeepsTint(waitingForStart: Bool) async throws {
        let playback: VC.Playback = waitingForStart
            ? .init(startDelay: 5, loopDelay: 0, rawLoopCount: 1)
            : .init(startDelay: 0, loopDelay: 0, rawLoopCount: 1)
        let (view, window) = try Self.makePlayer(playback: playback, tint: UIColor(red: 1, green: 0, blue: 1, alpha: 1))
        defer { window.isHidden = true }
        if waitingForStart {
            try await Self.waitUntil { view.isOnScreen }
        } else {
            _ = try await Self.frameOrder(view, until: { _ in view.animator?.isFinished == true })
        }
        view.layer.displayIfNeeded()
        #expect(view.layer.contents == nil, "before the theme change")
        #expect(Self.centerPixel(of: view).isMagenta, "before the theme change")

        window.overrideUserInterfaceStyle = .dark
        window.layoutIfNeeded()
        view.layer.displayIfNeeded()
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(view.layer.contents == nil)
        #expect(Self.centerPixel(of: view).isMagenta)
    }

    @Test("The same file decoded again does not restart the animation")
    func sameFileDoesNotRestart() async throws {
        let playback = VC.Playback(startDelay: 0, loopDelay: 0, rawLoopCount: 0)
        let (view, window) = try Self.makePlayer(playback: playback)
        defer { window.isHidden = true }
        _ = try await Self.frameOrder(view, until: { $0.contains(1) })
        let animator = try #require(view.animator)

        // A theme change makes the assets cache decode the file again into a new image.
        view.configure(image: try #require(UIImage.adaptyImage(data: Self.animatedWebP)), tint: nil, playback: playback)
        #expect(view.animator === animator)
        #expect(view.isAnimating)

        // Another file is another animation.
        view.configure(image: try #require(UIImage.adaptyImage(data: Self.otherAnimatedWebP())), tint: nil, playback: playback)
        #expect(view.animator !== animator)
    }

    private static func otherAnimatedWebP() -> Data {
        var data = animatedWebP
        data.append(contentsOf: [0, 0])
        return data
    }

    private static func writeAnimatedFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("anim-\(UUID().uuidString).webp")
        try animatedWebP.write(to: url)
        return url
    }

    // MARK: - Helpers

    private static func makePlayer(
        playback: VC.Playback,
        tint: UIColor? = nil,
        frame: CGRect = CGRect(x: 0, y: 0, width: 40, height: 20)
    ) throws -> (AdaptyUIAnimatedImagePlayerView, UIWindow) {
        let image = try #require(UIImage.adaptyImage(data: animatedWebP))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.isHidden = false
        let view = AdaptyUIAnimatedImagePlayerView(frame: frame)
        view.configure(image: image, tint: tint, playback: playback)
        window.addSubview(view)
        return (view, window)
    }

    /// Frame indexes in the order they were shown, without repeats in a row, until `done` or the timeout.
    /// Generous timeout: parallel suites on the main thread slow the display link down.
    private static func frameOrder(
        _ view: AdaptyUIAnimatedImagePlayerView,
        timeout: TimeInterval = 6,
        until done: ([Int]) -> Bool
    ) async throws -> [Int] {
        var order: [Int] = []
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let index = view.animator?.currentFrameIndex, order.last != index { order.append(index) }
            if done(order) { break }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        return order
    }

    private static func centerPixel(of view: UIView) -> UIColor {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
            view.layer.render(in: context.cgContext)
        }
        var pixel = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let cg = rendered.cgImage!
        context.draw(cg, in: CGRect(x: -CGFloat(cg.width) / 2, y: -CGFloat(cg.height) / 2, width: CGFloat(cg.width), height: CGFloat(cg.height)))
        return UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: CGFloat(pixel[3]) / 255)
    }

    private static func host(_ view: some View) async throws -> UIView {
        let host = UIHostingController(rootView: view.frame(width: 40, height: 20))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.isHidden = false
        try await Task.sleep(nanoseconds: 200_000_000)
        host.view.layoutIfNeeded()
        return host.view
    }

    private static func hostRemote(url: URL, playback: VC.Playback?) async throws -> (hit: MediaCacheHit?, animated: Bool) {
        var hit: MediaCacheHit?
        let host = UIHostingController(
            rootView: RemoteImage(url: url, placeholder: { EmptyView() }, onSuccess: { hit = $0 })
                .resizable()
                .playback(playback)
                .frame(width: 40, height: 20)
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }

        try await waitUntil { hit != nil }
        try await Task.sleep(nanoseconds: 150_000_000)
        host.view.layoutIfNeeded()
        return (hit, containsAnimatedView(host.view))
    }

    private static func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private static func containsAnimatedView(_ view: UIView) -> Bool {
        view is AnimatedImageView || view.subviews.contains(where: containsAnimatedView)
    }

    private static func player(in view: UIView) -> AdaptyUIAnimatedImagePlayerView? {
        view as? AdaptyUIAnimatedImagePlayerView ?? view.subviews.lazy.compactMap(player).first
    }
}

private extension UIColor {
    var rgb: (r: CGFloat, g: CGFloat, b: CGFloat) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b)
    }

    var isBlue: Bool { rgb.r < 0.1 && rgb.g < 0.1 && rgb.b > 0.9 }
    var isMagenta: Bool { rgb.r > 0.9 && rgb.g < 0.1 && rgb.b > 0.9 }
}

@MainActor
private final class OpacityModel: ObservableObject {
    @Published var opacity: Double = 0
}

private struct OpacityHost: View {
    @ObservedObject var model: OpacityModel
    let image: UIImage
    let playback: VC.Playback

    var body: some View {
        VStack {
            AdaptyUIResizableImage(uiImage: image, playback: playback)
                .frame(width: 40, height: 20)
        }
        .opacity(model.opacity)
    }
}

/// Serves canned bodies for registered URLs; anything else fails like a network error.
private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var responses: [URL: Data] = [:]

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "stub.adapty.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let data = Self.responses[url] else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "image/webp"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

#endif
