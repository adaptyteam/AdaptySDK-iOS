//
//  VC.Playback.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 04.12.2026.
//

import Foundation

extension VC {
    struct Playback: Sendable {
        let startDelay: TimeInterval
        let loopDelay: TimeInterval
        let loopCount: Int
    }
}

extension VC.Playback {
    @inline(__always) var playOnce: Bool { loopCount == 1 }
    @inline(__always) var playIndefinitely: Bool { loopCount <= 0 }
}
