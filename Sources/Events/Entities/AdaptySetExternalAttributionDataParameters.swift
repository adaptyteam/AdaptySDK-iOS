//
//  AdaptySetExternalAttributionDataParameters.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 03.12.2026.
//

import Foundation

struct AdaptySetExternalAttributionDataParameters: Sendable {
    let provider: AdaptyExternalAttributionProvider
    let attributionJson: String
}

extension AdaptySetExternalAttributionDataParameters: Codable {
    enum CodingKeys: String, CodingKey {
        case provider = "source"
        case attributionJson = "attribution_json"
    }
}
