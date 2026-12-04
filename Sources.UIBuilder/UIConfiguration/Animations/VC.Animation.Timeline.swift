//
//  VC.Animation.Timeline.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 16.01.2024
//

import Foundation

extension VC.Animation {
    struct Timeline: Sendable {
        let duration: TimeInterval
        let interpolator: Interpolator
        let startDelay: TimeInterval
        let loopMode: VC.LoopMode?
        let loopDelay: TimeInterval
        let pingPongDelay: TimeInterval
        /// Total number of plays, `0` — infinite.
        let loopCount: Int
    }
}

extension VC.Animation.Timeline {
    @inline(__always) var playOnce: Bool { loopMode == nil || loopCount == 1 }
    @inline(__always) var playIndefinitely: Bool { loopMode != nil && loopCount == 0 }

    /// Old `loopCount` semantics: `nil` — infinite.
    @available(*, deprecated, message: "Use loopCount, playOnce, playIndefinitely")
    @inline(__always) var loopCountLegacy: Int? { playIndefinitely ? nil : loopCount }
}
