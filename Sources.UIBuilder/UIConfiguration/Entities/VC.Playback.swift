//
//  VC.Playback.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 04.12.2026.
//

import Foundation

extension VC {
    // TODO: 5.3.0 Hashable - почему не достаточно Equatable ?
    // данный экземпляр не стоит использовать как уникальный ключ - это не надежно !!
    struct Playback: Sendable,  Hashable {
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
