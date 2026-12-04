//
//  Schema.Playback.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 04.12.2026.
//

import Foundation

extension Schema {
    typealias Playback = VC.Playback
}

extension Schema.Playback {
    static let `default` = Self(
        startDelay: 0.0,
        loopDelay: 0.0,
        loopCount: 0
    )
}

extension Schema.Playback: Decodable {
    enum CodingKeys: String, CodingKey {
        case startDelay = "start_delay"
        case legacyLoop = "loop"
        case loopDelay = "loop_delay"
        case loopCount = "loop_count"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaultValue = Self.default

        startDelay = try (container.decodeIfPresent(TimeInterval.self, forKey: .startDelay)).map { $0 / 1000.0 } ?? defaultValue.startDelay

        loopDelay = try (container.decodeIfPresent(TimeInterval.self, forKey: .loopDelay)).map { $0 / 1000.0 } ?? defaultValue.loopDelay

        // `loop: false` plays once and ignores `loop_count`; otherwise `loop_count` decides (absent = infinite).
        loopCount = if try container.decodeIfPresent(Bool.self, forKey: .legacyLoop) == false {
            1
        } else {
            try container.decodeIfPresent(Int.self, forKey: .loopCount) ?? defaultValue.loopCount
        }
    }
}
