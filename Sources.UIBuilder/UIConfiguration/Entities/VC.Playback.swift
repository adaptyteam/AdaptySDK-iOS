//
//  VC.Playback.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 04.12.2026.
//

import Foundation

extension VC {
    struct Playback: Sendable, Equatable {
        let startDelay: TimeInterval
        let loopDelay: TimeInterval
        let rawLoopCount: UInt
    }
}

extension VC.Playback {
    @inline(__always) var playOnce: Bool { rawLoopCount == 1 }
    @inline(__always) var playIndefinitely: Bool { rawLoopCount == 0 }
    @inline(__always) var finiteLoopCountOrNil: UInt? { rawLoopCount == 0 ? nil : rawLoopCount }
    @inline(__always) var finiteLoopCountOrSafeMax: UInt { rawLoopCount == 0 ? LoopCount.safeMaxCount : rawLoopCount }


    @inline(__always)
    var loopCount: LoopCount { LoopCount(rawValue: rawLoopCount) }
}
