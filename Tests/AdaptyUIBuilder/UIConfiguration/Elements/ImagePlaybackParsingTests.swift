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

    @Test("Any playback key creates playback")
    func present() throws {
        let value = try #require(try playback(["loop_count": 2]))
        #expect(value.loopCount == 2)
        #expect(try playback(["start_delay": 100])?.playIndefinitely == true)
    }
}
