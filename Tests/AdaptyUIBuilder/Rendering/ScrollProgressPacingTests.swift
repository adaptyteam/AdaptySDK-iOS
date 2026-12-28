//
//  ScrollProgressPacingTests.swift
//  AdaptyUIBuilderTests
//

@testable import AdaptyUIBuilder
import Testing

@Suite(
    "AdaptyUIBuilder Tests",
    .component("AdaptyUIBuilder"),
    .epic("Scroll Bindings"),
    .feature("Scroll Progress"),
    .risk(.normal),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic)
)
struct ScrollProgressPacingTests {
    private func pacing(cost: Double?) -> ScrollProgressPacing {
        var pacing = ScrollProgressPacing()
        pacing.didSend(0.5, at: 10)
        if let cost { pacing.didMeasure(cost: cost) }
        return pacing
    }

    private func isClose(_ value: Double?, _ expected: Double) -> Bool {
        value.map { abs($0 - expected) < 1e-6 } ?? false
    }

    @Test func firstPositionIsSentAtOnce() {
        #expect(ScrollProgressPacing().delay(of: 0.3, at: 10) == 0)
    }

    @Test func samePositionIsNotSentAgain() {
        #expect(pacing(cost: 0).delay(of: 0.5, at: 100) == nil)
    }

    @Test func smallStepIsSent() {
        #expect(pacing(cost: 0).delay(of: 0.5001, at: 10.001) == 0)
    }

    @Test func pauseGrowsWithTheCostUpToTheLimit() {
        #expect(pacing(cost: 0.006).delay(of: 0.6, at: 10) == 0)
        #expect(pacing(cost: 0.011).delay(of: 0.6, at: 10.016) == 0)
        #expect(isClose(pacing(cost: 0.018).delay(of: 0.6, at: 10.03), 0.01))
        #expect(isClose(pacing(cost: 0.06).delay(of: 0.6, at: 10), 0.1))
    }

    @Test func pauseIsTheLongestUntilTheCostIsKnown() {
        #expect(isClose(pacing(cost: nil).delay(of: 0.6, at: 10), 0.1))
    }

    @Test func endsDoNotWait() {
        #expect(pacing(cost: 1).delay(of: 0, at: 10) == 0)
        #expect(pacing(cost: 1).delay(of: 1, at: 10) == 0)
    }
}
