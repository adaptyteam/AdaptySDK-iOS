//
//  Schema.AnimatedImage.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 28.12.2026.
//

import Foundation

extension Schema {
    struct AnimatedImage: Sendable {
        let image: VC.Image
    }
}

extension Schema.AnimatedImage: SchemaSimpleElement {
    @inlinable
    func buildElement(
        _: Schema.ConfigurationBuilder,
        _ properties: VC.Element.Properties?
    ) -> VC.Element {
        .image(image, properties)
    }
}

extension Schema.AnimatedImage: Decodable {
    init(from decoder: Decoder) throws {
        let still = try Schema.Image(from: decoder)
        image = try .init(
            asset: still.asset,
            aspect: still.aspect,
            tint: still.tint,
            playback: Schema.Playback(from: decoder)
        )
    }
}
