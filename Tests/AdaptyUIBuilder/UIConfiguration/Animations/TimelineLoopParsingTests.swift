@testable import AdaptyUIBuilder
import Foundation
import Testing

@Suite("Timeline Loop Parsing", .tags(.codable))
struct TimelineLoopParsingTests {
    private func timeline(_ fields: [String: any Sendable]) throws -> VC.Animation.Timeline {
        try Json(deserilized: fields).decode(Schema.Animation.Timeline.self)
    }

    @Test("Without loop plays once", arguments: [nil, 0, 3, -1] as [Int?])
    func noLoop(count: Int?) throws {
        let value = try timeline(count.map { ["loop_count": $0] } ?? [:])
        #expect(value.loopMode == nil)
        #expect(value.playOnce)
        #expect(!value.playIndefinitely)
    }

    @Test("Without loop, loop fields are not read")
    func loopFieldsIgnored() throws {
        let value = try timeline(["loop_count": "x", "loop_delay": "x", "ping_pong_delay": "x"])
        #expect(value.rawLoopCount == 1)
        #expect(value.loopDelay == 0)
        #expect(value.pingPongDelay == 0)
    }

    @Test("loop_count absent is infinite")
    func infinite() throws {
        let value = try timeline(["loop": "normal"])
        #expect(value.rawLoopCount == 0)
        #expect(value.playIndefinitely)
        #expect(!value.playOnce)
    }

    @Test("Zero or negative loop_count plays once", arguments: [(0, 1), (-1, 1), (-5, 1)])
    func zeroOrNegative(count: Int, expected: Int) throws {
        let value = try timeline(["loop": "normal", "loop_count": count])
        #expect(value.rawLoopCount == expected)
        #expect(value.playOnce)
        #expect(!value.playIndefinitely)
    }

    @Test("Positive loop_count is kept", arguments: [1, 3])
    func finite(count: Int) throws {
        let value = try timeline(["loop": "ping_pong", "loop_count": count])
        #expect(value.rawLoopCount == count)
        #expect(!value.playIndefinitely)
        #expect(value.playOnce == (count == 1))
    }
}
