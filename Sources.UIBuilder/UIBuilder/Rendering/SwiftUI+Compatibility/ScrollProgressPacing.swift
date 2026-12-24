//
//  ScrollProgressPacing.swift
//  AdaptyUIBuilder
//

import Foundation

/// How soon the next position of a scroll may follow the previous one.
///
/// Every position updates the whole screen, and what that takes differs tenfold between
/// a short screen and a long one. The pause grows with it: a light screen hears about
/// every frame, a heavy one is left with time to scroll.
struct ScrollProgressPacing {
    static let maxPause: TimeInterval = 0.1
    /// An update this cheap fits into a frame next to the scroll itself. The measured cost
    /// includes some work of the next frame, so it is not zero even for an empty screen.
    static let freeCost: TimeInterval = 0.008
    /// Seconds of the pause for each second over `freeCost`.
    static let pauseFactor = 4.0

    private(set) var sent: Double?
    private var sentAt: TimeInterval = 0
    private var pause = Self.maxPause

    /// Zero if `progress` may be sent now, `nil` if there is nothing new in it.
    func delay(of progress: Double, at now: TimeInterval) -> TimeInterval? {
        guard let sent else { return 0 }
        guard progress != sent else { return nil }
        // The ends are where the flow shows or hides something.
        if progress <= 0 || progress >= 1 { return 0 }
        return max(sentAt + pause - now, 0)
    }

    mutating func didSend(_ progress: Double, at now: TimeInterval) {
        sent = progress
        sentAt = now
    }

    mutating func didMeasure(cost: TimeInterval) {
        pause = min(max(cost - Self.freeCost, 0) * Self.pauseFactor, Self.maxPause)
    }
}
