@testable import AdaptyUIBuilder
import Foundation
import Testing

@Suite("Video Playback Parsing", .tags(.codable))
struct VideoPlaybackParsingTests {
    private func playback(_ fields: [String: any Sendable]) throws -> VC.Playback {
        var object: [String: any Sendable] = ["type": "video", "asset_id": "video"]
        object.merge(fields) { $1 }
        return try Json(deserilized: object).decode(Schema.VideoPlayer.self).playback
    }

    @Test("Missing loop keeps looping")
    func defaultLoop() throws {
        let value = try playback([:])
        #expect(value.startDelay == 0)
        #expect(value.playIndefinitely)
    }

    @Test("Boolean loop", arguments: [(true, 0), (false, 1)])
    func booleanLoop(flag: Bool, expectedCount: Int) throws {
        #expect(try playback(["loop": flag]).rawLoopCount == expectedCount)
    }

    @Test("loop_count with loop absent or true", arguments: [0, 1, 3, -1])
    func loopCount(count: Int) throws {
        let expected = max(count, 0)
        #expect(try playback(["loop_count": count]).rawLoopCount == expected)
        #expect(try playback(["loop": true, "loop_count": count]).rawLoopCount == expected)
    }

    @Test("loop false ignores loop_count")
    func loopFalseWins() throws {
        #expect(try playback(["loop": false, "loop_count": 3]).rawLoopCount == 1)
    }

    @Test("Playback fields")
    func fields() throws {
        let value = try playback([
            "start_delay": 500,
            "loop_delay": 1000,
            "loop_count": 3,
        ])
        #expect(value.startDelay == 0.5)
        #expect(value.loopDelay == 1.0)
        #expect(value.rawLoopCount == 3)
    }

    @Test("Negative delays are clamped to 0")
    func negativeDelays() throws {
        let value = try playback(["start_delay": -500, "loop_delay": -1000])
        #expect(value.startDelay == 0)
        #expect(value.loopDelay == 0)
    }
}
