@testable import AdaptyUIBuilder
import Foundation
import Testing

@Suite("Image Playback Parsing", .tags(.codable))
struct ImagePlaybackParsingTests {
    private func playback(_ fields: [String: any Sendable]) throws -> VC.Playback? {
        var object: [String: any Sendable] = ["type": "image", "asset_id": "image"]
        object.merge(fields) { $1 }
        return try Json(deserilized: object).decode(Schema.Image.self).playback
    }

    @Test("No playback keys means no playback")
    func absent() throws {
        #expect(try playback([:]) == nil)
    }

    @Test("Null playback keys mean no playback")
    func null() throws {
        #expect(try playback(["loop_count": NSNull()]) == nil)
        #expect(try playback(["start_delay": NSNull(), "loop": NSNull()]) == nil)
    }

    @Test("Any playback key creates playback")
    func present() throws {
        let value = try #require(try playback(["loop_count": 2]))
        #expect(value.rawLoopCount == 2)
    }

    @Test("Image playback reads loop and delays in ms, clamps negative delays")
    func values() throws {
        #expect(try #require(try playback(["loop": false, "loop_count": 3])).playOnce)
        let value = try #require(try playback(["start_delay": 300, "loop_delay": -100]))
        #expect(value.startDelay == 0.3)
        #expect(value.loopDelay == 0)
    }

    @Test("Non-boolean loop fails decoding")
    func nonBooleanLoopThrows() {
        #expect(throws: DecodingError.self) { try playback(["loop": "normal"]) }
    }

    @Test("Zero or negative loop_count plays indefinitely", arguments: [0, -1, -3])
    func nonPositiveLoopCount(count: Int) throws {
        #expect(try #require(try playback(["loop_count": count])).playIndefinitely)
    }

    @Test("start_delay alone plays indefinitely")
    func startDelayOnly() throws {
        let value = try #require(try playback(["start_delay": 100]))
        #expect(value.startDelay == 0.1)
        #expect(value.playIndefinitely)
    }
}
