//
//  AdaptySetIntegrationIdentifiersParameters.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 03.12.2026.
//

import Foundation

struct AdaptySetIntegrationIdentifiersParameters: Sendable {
    let identifiers: [String: String]

    init(identifiers: [AdaptyIntegrationIdentifier]) {
        self.identifiers = identifiers.asDictionary
    }
}

extension AdaptySetIntegrationIdentifiersParameters: Codable {
    enum CodingKeys: String, CodingKey {
        case identifiers
    }
}
