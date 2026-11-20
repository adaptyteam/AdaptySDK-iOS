//
//  Schema.Image.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 20.01.2023
//

import Foundation

extension Schema {
    typealias Image = VC.Image
}

extension Schema.Image: SchemaSimpleElement {
    @inlinable
    func buildElement(
        _: Schema.ConfigurationBuilder,
        _ properties: VC.Element.Properties?
    ) -> VC.Element {
        try .image(self, properties)
    }
}

extension Schema.Image: Decodable {
    enum CodingKeys: String, CodingKey {
        case assetId = "asset_id"
        case aspect
        case tintAssetId = "tint"
        case playback
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let asset = try container.decode(Schema.AssetReference.self, forKey: .assetId)
        if asset.isColor {
            throw DecodingError.dataCorruptedError(
                forKey: .assetId,
                in: container,
                debugDescription: "Image asset_id should not be a color"
            )
        }
        try self.init(
            asset: asset,
            aspect: container.decodeIfPresent(Schema.AspectRatio.self, forKey: .aspect) ?? .default,
            tint: container.decodeIfPresent(Schema.AssetReference.self, forKey: .tintAssetId),
            playback: container.decodeIfPresent(Schema.Image.Playback.self, forKey: .playback)
        )
    }
}

extension Schema.Image.Playback: Decodable {
    enum CodingKeys: String, CodingKey {
        case loop
        case loopCount = "loop_count"
        case startDelay = "start_delay"
        case loopDelay = "loop_delay"
    }

    /// Tolerant on purpose: `loop` is not checked (any value, including a future `ping_pong`, plays as
    /// `normal`), unknown keys are ignored, and a `loop_count` below 1 that the schema rejects means
    /// "repeat forever", like a missing one.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let loopCount = try container.decodeIfPresent(Int.self, forKey: .loopCount)
        try self.init(
            loopCount: loopCount.flatMap { $0 >= 1 ? $0 : nil },
            startDelay: max(0, container.decodeIfPresent(TimeInterval.self, forKey: .startDelay) ?? 0) / 1000.0,
            loopDelay: max(0, container.decodeIfPresent(TimeInterval.self, forKey: .loopDelay) ?? 0) / 1000.0
        )
    }
}
