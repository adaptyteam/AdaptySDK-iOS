//
//  Schema.Animation.Timeline.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 25.11.2025.
//

import Foundation

extension Schema.Animation.Timeline {
    static let `default` = Self(
        duration: 0.3,
        interpolator: .default,
        startDelay: 0.0,
        loopMode: nil,
        loopDelay: 0.0,
        pingPongDelay: 0.0,
        rawLoopCount: 1
    )
}

extension Schema.Animation.Timeline: Decodable {
    enum CodingKeys: String, CodingKey {
        case startDelay = "start_delay"
        case loopMode = "loop"
        case loopDelay = "loop_delay"
        case pingPongDelay = "ping_pong_delay"
        case rawLoopCount = "loop_count"
        case duration
        case interpolator
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaultValue = Self.default

        duration = try (container.decodeIfPresent(TimeInterval.self, forKey: .duration)).map { max(0, $0 / 1000.0) } ?? defaultValue.duration

        interpolator = try (container.decodeIfPresent(Schema.Animation.Interpolator.self, forKey: .interpolator)) ?? .default

        startDelay = try (container.decodeIfPresent(TimeInterval.self, forKey: .startDelay)).map { max(0, $0 / 1000.0) } ?? defaultValue.startDelay

        loopMode = try container.decodeIfPresent(Schema.LoopMode.self, forKey: .loopMode) ?? defaultValue.loopMode

        guard loopMode != nil else {
            loopDelay = defaultValue.loopDelay
            pingPongDelay = defaultValue.pingPongDelay
            rawLoopCount = defaultValue.rawLoopCount
            return
        }

        loopDelay = try (container.decodeIfPresent(TimeInterval.self, forKey: .loopDelay)).map { max(0, $0 / 1000.0) } ?? defaultValue.loopDelay

        pingPongDelay = try (container.decodeIfPresent(TimeInterval.self, forKey: .pingPongDelay)).map { max(0, $0 / 1000.0) } ?? defaultValue.pingPongDelay

        // `loop_count` 0 or negative plays once; absent means infinite.
        rawLoopCount = try container.decodeIfPresent(Int.self, forKey: .rawLoopCount).map { $0 <= 0 ? 1 : min(UInt($0), LoopCount.safeMaxCount) } ?? 0
    }
}
