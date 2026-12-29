//
//  VideoPlaybackTests.swift
//  AdaptyTests
//
//  Playback of the video element by `VC.Playback`.
//

#if canImport(UIKit)

@testable import AdaptyUIBuilder
import AVFoundation
import AVKit
import Foundation
import SwiftUI
import Testing
import UIKit

@Suite(
    "Video Playback",
    .component("AdaptyUIBuilder"),
    .epic("Video"),
    .feature("Playback"),
    .risk(.normal),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic),
    .serialized
)
@MainActor
struct VideoPlaybackTests {
    private static let duration: TimeInterval = 0.3

    @Test("loop_count plays that many loops and stops on the last frame", arguments: [1, 3] as [UInt])
    func finiteLoops(count: UInt) async throws {
        let run = try await Run(.init(startDelay: 0, loopDelay: 0, rawLoopCount: count))
        defer { run.finish() }

        run.manager.start()
        try await Self.waitUntil { run.ends.count >= count }
        #expect(run.ends.count == count)

        try await Self.sleep(Self.duration * 3)
        #expect(run.ends.count == count)
        #expect(run.player.rate == 0)
        #expect(run.player.currentTime().seconds >= Self.duration - 0.05)
    }

    @Test("loop_count 0 repeats")
    func infiniteLoops() async throws {
        let run = try await Run(.init(startDelay: 0, loopDelay: 0, rawLoopCount: 0))
        defer { run.finish() }

        run.manager.start()
        try await Self.waitUntil { run.ends.count >= 4 }
        #expect(run.ends.count >= 4)
        #expect(run.player.rate > 0)
    }

    @Test("start_delay holds the first frame")
    func startDelay() async throws {
        let run = try await Run(.init(startDelay: 0.5, loopDelay: 0, rawLoopCount: 1))
        defer { run.finish() }

        let startedAt = Date()
        run.manager.start()
        #expect(run.player.rate == 0)
        try await Self.waitUntil { !run.ends.isEmpty }
        let end = try #require(run.ends.first)
        #expect(end.timeIntervalSince(startedAt) >= 0.5 + Self.duration - 0.05)
    }

    @Test("loop_delay holds the last frame between loops")
    func loopDelay() async throws {
        let run = try await Run(.init(startDelay: 0, loopDelay: 0.5, rawLoopCount: 2))
        defer { run.finish() }

        run.manager.start()
        try await Self.waitUntil { run.ends.count == 1 }
        #expect(run.player.rate == 0)
        #expect(run.player.currentTime().seconds >= Self.duration - 0.05)

        try await Self.waitUntil { run.ends.count == 2 }
        try #require(run.ends.count == 2)
        #expect(run.ends[1].timeIntervalSince(run.ends[0]) >= 0.5 + Self.duration - 0.05)
    }

    @Test("pause holds a delay, resume waits out the rest of it; the next start counts loops anew")
    func pauseDuringDelay() async throws {
        let run = try await Run(.init(startDelay: 1.5, loopDelay: 0, rawLoopCount: 1))
        defer { run.finish() }

        run.manager.start()
        try await Self.sleep(1)
        run.manager.pause()
        try await Self.sleep(1)
        #expect(run.ends.isEmpty)
        #expect(run.player.rate == 0)

        let resumedAt = Date()
        run.manager.resume()
        #expect(run.player.rate == 0)
        try await Self.waitUntil { run.ends.count == 1 }
        let end = try #require(run.ends.first)
        #expect(end.timeIntervalSince(resumedAt) < 1.5, "the delay did not begin anew")

        run.manager.start()
        try await Self.waitUntil { run.ends.count == 2 }
        #expect(run.ends.count == 2)
    }

    @Test("pause keeps the frame, resume goes on from it")
    func pauseDuringLoop() async throws {
        let run = try await Run(.init(startDelay: 0, loopDelay: 0, rawLoopCount: 1), duration: 2)
        defer { run.finish() }

        run.manager.start()
        try await Self.waitUntil { run.player.currentTime().seconds > 0.5 }
        run.manager.pause()
        let pausedAt = run.player.currentTime().seconds
        #expect(pausedAt > 0.5)
        try await Self.sleep(0.3)
        #expect(abs(run.player.currentTime().seconds - pausedAt) < 0.1)

        run.manager.resume()
        #expect(run.player.currentTime().seconds >= pausedAt - 0.1)
        try await Self.waitUntil { run.ends.count == 1 }
        #expect(run.ends.count == 1)
    }

    // MARK: - Visibility

    @Test("Views that share a player: a new view restarts it, the last one to leave pauses it")
    func sharedPlayer() async throws {
        let run = try await Run(.init(startDelay: 0, loopDelay: 0, rawLoopCount: 1))
        defer { run.finish() }
        let first = NSObject(), second = NSObject()

        run.manager.setActive(true, view: ObjectIdentifier(first))
        try await Self.waitUntil { run.ends.count == 1 }
        // A finished video stays finished when its view comes back.
        run.manager.setActive(false, view: ObjectIdentifier(first))
        run.manager.setActive(true, view: ObjectIdentifier(first))
        #expect(run.player.rate == 0)

        run.manager.setActive(true, view: ObjectIdentifier(second))
        #expect(run.player.rate > 0)
        run.manager.forget(view: ObjectIdentifier(first))
        #expect(run.player.rate > 0)
        run.manager.forget(view: ObjectIdentifier(second))
        #expect(run.player.rate == 0)
    }

    @Test("The element starts once it can be seen, plays on when scrolled away and pauses out of the window")
    func elementVisibility() async throws {
        let run = try await Run(.init(startDelay: 0.3, loopDelay: 0, rawLoopCount: 1), duration: 3)
        defer { run.finish() }

        let host = UIHostingController(rootView: AdaptyUIVideoPlayerView(
            player: run.player,
            manager: run.manager,
            videoGravity: .resizeAspect
        ))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let root = UIViewController()
        window.rootViewController = root
        window.isHidden = false
        defer { window.isHidden = true }
        root.addChild(host)
        host.view.frame = CGRect(x: 500, y: 0, width: 64, height: 64)
        root.view.addSubview(host.view)
        host.didMove(toParent: root)

        try await Self.sleep(1)
        #expect(run.player.currentTime().seconds == 0)

        let appearedAt = Date()
        host.view.frame.origin.x = 0
        try await Self.waitUntil { run.player.currentTime().seconds > 0.5 }
        #expect(Date().timeIntervalSince(appearedAt) >= 0.3 + 0.5 - 0.05)

        // Out of the window: paused, then goes on from there.
        host.view.removeFromSuperview()
        #expect(run.player.rate == 0)
        let pausedAt = run.player.currentTime().seconds
        try await Self.sleep(0.3)
        root.view.addSubview(host.view)
        try await Self.waitUntil { run.player.rate > 0 }
        #expect(run.player.rate > 0)
        #expect(run.player.currentTime().seconds >= pausedAt - 0.1)

        // Scrolled away or transparent: plays to the end.
        host.view.frame.origin.x = 500
        host.view.alpha = 0
        try await Self.sleep(0.3)
        #expect(run.player.rate > 0)
        try await Self.waitUntil { run.ends.count == 1 }
        #expect(run.ends.count == 1)

        // Finished: another appearance neither replays it nor repeats the action.
        host.view.frame.origin.x = 0
        host.view.alpha = 1
        try await Self.sleep(0.5)
        #expect(run.ends.count == 1)
        #expect(run.player.rate == 0)
    }

    @Test("A part cut off by an ancestor is not on screen, though it is inside the window")
    func clippedIsNotOnScreen() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        window.isHidden = false
        defer { window.isHidden = true }
        let clip = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let page = UIView(frame: CGRect(x: 100, y: 0, width: 100, height: 100))
        window.addSubview(clip)
        clip.addSubview(page)

        #expect(page.computeIsOnScreen())
        clip.clipsToBounds = true
        #expect(!page.computeIsOnScreen())
        clip.bounds.origin.x = 50 // scrolled half a page
        #expect(page.computeIsOnScreen())
    }

    @Test("A view that peeks out is not mostly on screen; one larger than the window or its clip can be")
    func mostlyOnScreen() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        window.isHidden = false
        defer { window.isHidden = true }
        let clip = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        let view = UIView()
        window.addSubview(clip)
        clip.addSubview(view)
        func isMostlyOnScreen(x: CGFloat, width: CGFloat) -> Bool {
            view.frame = CGRect(x: x, y: 0, width: width, height: 100)
            return view.computeIsMostlyOnScreen()
        }

        #expect(isMostlyOnScreen(x: 0, width: 100))
        #expect(isMostlyOnScreen(x: 250, width: 100))
        #expect(!isMostlyOnScreen(x: 260, width: 100))
        #expect(isMostlyOnScreen(x: 0, width: 2000))

        clip.clipsToBounds = true
        #expect(isMostlyOnScreen(x: 150, width: 100))
        #expect(!isMostlyOnScreen(x: 160, width: 100))
        #expect(isMostlyOnScreen(x: -900, width: 2000))
        #expect(!isMostlyOnScreen(x: 110, width: 2000))

        // A scaled ancestor changes the sizes, not the share.
        clip.transform = .init(scaleX: 0.5, y: 0.5)
        #expect(isMostlyOnScreen(x: 150, width: 100))
        #expect(!isMostlyOnScreen(x: 160, width: 100))
    }

    // MARK: - Players of the elements

    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test("Screens with the same video: the next one plays, the previous one is not rewound, coming back takes its player")
    func sameVideoOnScreens() async throws {
        let flow = try await Flow(transitionDuration: 500)
        defer { flow.finish() }

        flow.open("first")
        try await Self.waitUntil { flow.players.first?.currentTime().seconds ?? 0 > 0.3 }
        let first = try #require(flow.players.first)
        #expect(first.rate > 0)

        flow.open("second")
        try await Self.waitUntil { flow.players.count == 2 }
        try #require(flow.players.count == 2, "both screens are mounted during the transition")
        let second = try #require(flow.players.first { $0 !== first })
        #expect(first.currentTime().seconds >= 0.3)

        try await Self.waitUntil { flow.players.count == 1 }
        #expect(flow.players.first === second)
        #expect(first.rate == 0)
        #expect(second.rate > 0)
        let time = second.currentTime().seconds
        try await Self.waitUntil { second.currentTime().seconds > time + 0.2 }
        #expect(second.currentTime().seconds > time + 0.2)

        flow.open("first")
        try await Self.waitUntil { flow.players.count == 1 && flow.players.first !== second }
        #expect(flow.players.first === first)
        #expect(first.rate > 0)
        #expect(second.rate == 0)
    }

    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test("The same video in the navigator and on its screen has two players, a transition does not touch the first")
    func sameVideoInNavigator() async throws {
        let flow = try await Flow(transitionDuration: 300, navigatorHasVideo: true)
        defer { flow.finish() }

        flow.open("first")
        try await Self.waitUntil { flow.players.count == 2 && flow.players.allSatisfy { $0.rate > 0 } }
        let players = flow.players
        try #require(players.count == 2)
        #expect(players[0] !== players[1])

        flow.open("second")
        try await Self.waitUntil { flow.players.count == 3 }
        try await Self.waitUntil { flow.players.count == 2 }
        let kept = players.filter { player in flow.players.contains { $0 === player } }
        #expect(kept.count == 1, "the player of the navigator stays")
        #expect(flow.players.allSatisfy { $0.rate > 0 })
    }

    // MARK: - Tools

    /// A flow of two screens with the same video, on a window.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @MainActor
    private final class Flow {
        private let url: URL
        private let configuration: AdaptyUIBuilder.FlowConfiguration
        private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 400))

        /// Players of the video elements that are mounted now.
        var players: [AVPlayer] {
            func collect(_ controller: UIViewController) -> [AVPlayer] {
                ((controller as? AVPlayerViewController)?.player).map { [$0] } ?? controller.children.flatMap(collect)
            }
            return window.rootViewController.map(collect) ?? []
        }

        init(transitionDuration: Int, navigatorHasVideo: Bool = false) async throws {
            url = try await VideoPlaybackTests.writeVideo(duration: 5)
            let video = #"{ "type": "box", "width": 100, "height": 100, "content": { "type": "video", "asset_id": "clip" } }"#
            let holder = #"{ "type": "screen_holder" }"#
            let content = navigatorHasVideo ? #"{ "type": "v_stack", "content": [\#(video), \#(holder)] }"# : holder
            let schema = try AdaptyUISchema(
                from: """
                {
                  "format": "5.3.0",
                  "assets": [
                    { "type": "color", "id": "white", "value": "#FFFFFFFF" },
                    { "type": "video", "id": "clip", "url": "\(url.absoluteString)", "image": { "value": "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==" } }
                  ],
                  "navigators": { "default": {
                    "background": "white", "order": 0, "content": \(content),
                    "transitions": { "forward": {
                      "is_incoming_on_top": true,
                      "incoming": [{ "type": "opacity", "duration": \(transitionDuration), "opacity": { "start": 0.5, "end": 1 } }]
                    } }
                  } },
                  "screens": { "first": { "content": \(video) }, "second": { "content": \(video) } },
                  "scripts": [{ "type": "js", "content": "function handleSDKEvent(e) { SDK.openScreen({ type: e.payload.id, instanceId: e.payload.id, transitionId: 'forward' }); }" }]
                }
                """,
                configuration: .init(device: .phone)
            )
            configuration = try await AdaptyUIBuilder.getPaywallConfiguration(
                forSchema: schema,
                localeId: "en",
                products: [],
                tagResolver: nil,
                timerResolver: nil,
                assetsResolver: nil
            )
            window.rootViewController = UIHostingController(
                rootView: AdaptyUIFlowView(flowConfiguration: configuration, didReceiveError: { Issue.record($0) })
            )
            window.isHidden = false
        }

        func open(_ screen: String) {
            configuration.sendAppMessage(["id": screen])
        }

        func finish() {
            window.isHidden = true
            window.rootViewController = nil
            try? FileManager.default.removeItem(at: url)
        }
    }

    @MainActor
    private final class Run {
        let manager: AdaptyUIVideoPlayerManager
        let player: AVPlayer
        private(set) var ends: [Date] = []
        private let url: URL

        init(_ playback: VC.Playback, duration: TimeInterval = VideoPlaybackTests.duration) async throws {
            url = try await VideoPlaybackTests.writeVideo(duration: duration)
            manager = AdaptyUIVideoPlayerManager(asset: AVURLAsset(url: url), playback: playback)
            player = try #require(manager.player)
            manager.onPlayToEnd = { [weak self] in self?.ends.append(Date()) }
            try await VideoPlaybackTests.waitUntil { [manager] in manager.playerState.isReady }
            try #require(manager.playerState.isReady)
            #expect(player.rate == 0, "a new player waits for start()")
        }

        func finish() {
            manager.pause()
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func sleep(_ seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private static func waitUntil(timeout: TimeInterval = 10, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, !condition() { try await sleep(0.01) }
    }

    /// 64x64 black H.264, 30 fps.
    private static func writeVideo(duration: TimeInterval) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 64,
            AVVideoHeightKey: 64,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        try #require(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
        let frame = try #require(buffer)
        let frameCount = Int(duration * 30)
        for index in 0 ..< frameCount {
            try await waitUntil { input.isReadyForMoreMediaData }
            try #require(adaptor.append(frame, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 30)))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frameCount), timescale: 30))
        await writer.finishWriting()
        try #require(writer.status == .completed)
        return url
    }
}

#endif
