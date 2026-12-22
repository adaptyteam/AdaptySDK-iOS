//
//  VideoPlaybackTests.swift
//  AdaptyTests
//
//  Playback of the video element by `VC.Playback`.
//

#if canImport(UIKit)

@testable import AdaptyUIBuilder
import AVFoundation
import Foundation
import Testing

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

    @Test("stop cancels a delayed start; the next start counts loops anew")
    func stopAndRestart() async throws {
        let run = try await Run(.init(startDelay: 0.2, loopDelay: 0, rawLoopCount: 1))
        defer { run.finish() }

        run.manager.start()
        run.manager.stop()
        try await Self.sleep(0.8)
        #expect(run.ends.isEmpty)
        #expect(run.player.rate == 0)

        for count in 1 ... 2 {
            run.manager.start()
            try await Self.waitUntil { run.ends.count == count }
            #expect(run.ends.count == count)
        }
    }

    // MARK: - Tools

    @MainActor
    private final class Run {
        let manager: AdaptyUIVideoPlayerManager
        let player: AVPlayer
        private(set) var ends: [Date] = []
        private let url: URL

        init(_ playback: VC.Playback) async throws {
            url = try await VideoPlaybackTests.writeVideo()
            manager = AdaptyUIVideoPlayerManager(asset: AVURLAsset(url: url), playback: playback)
            player = try #require(manager.player)
            manager.onPlayToEnd = { [weak self] in self?.ends.append(Date()) }
            try await VideoPlaybackTests.waitUntil { [manager] in manager.playerState.isReady }
            try #require(manager.playerState.isReady)
            #expect(player.rate == 0, "a new player waits for start()")
        }

        func finish() {
            manager.stop()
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
    private static func writeVideo() async throws -> URL {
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
