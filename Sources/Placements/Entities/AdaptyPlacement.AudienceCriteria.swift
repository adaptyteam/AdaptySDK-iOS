//
//  AdaptyPlacement.AudienceCriteria.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 21.12.2026.
//

import Foundation

extension AdaptyPlacement {
    struct AudienceCriteria: Hashable, Sendable {
        let segmentId: String
        let crossPlacementEligible: Bool
    }
}

extension AdaptyPlacement.AudienceCriteria? {
    static let defaultAudience: AdaptyPlacement.AudienceCriteria? = nil
    var crossPlacementEligible: Bool {
        self?.crossPlacementEligible ?? false
    }
}
