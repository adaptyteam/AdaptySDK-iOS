//
//  VC.Playback.LoopCount.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 04.12.2026.
//

import Foundation

extension VC.Playback {
    enum LoopCount: Sendable, Hashable {
        static let once: Self = .finite(count: 1)
        case infinite
        case finite(count: UInt)
    }
}

extension VC.Playback.LoopCount: RawRepresentable {

    static let safeMaxCount: UInt = 1 << 32

    /// `.finite(count: 0)` is invalid, build values through this init.
    @inlinable
    init(rawValue: UInt) {
        self = rawValue == 0 ? .infinite : .finite(count: rawValue)
    }

    @inlinable
    var rawValue: UInt {
        switch self {
        case .infinite: 0
        case let .finite(count): count
        }
    }
}
