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
        let rawLoopCount: UInt
    }
}


extension VC.Animation.Timeline {
    typealias LoopCount = VC.Playback.LoopCount

    @inline(__always) var playOnce: Bool { rawLoopCount == 1 }
    @inline(__always) var playIndefinitely: Bool { rawLoopCount == 0 }
    @inline(__always) var finiteLoopCountOrNil: UInt? { rawLoopCount == 0 ? nil: rawLoopCount }
    @inline(__always) var finiteLoopCountAsInt: Int? { rawLoopCount == 0 ? nil: Int(min(rawLoopCount , LoopCount.safeMaxCount)) }
    @inline(__always) var finiteLoopCountOrSafeMax: UInt { rawLoopCount == 0 ? LoopCount.safeMaxCount : rawLoopCount }


    @inline(__always)
    var loopCount: LoopCount { LoopCount(rawValue: rawLoopCount) }
}

