//
//  Event.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 14.09.2024
//

import Foundation

enum Event: Sendable {
    case appOpened
    case flowShowed(AdaptyFlowShowedParameters)
    case flowAnalytics(AdaptyFlowAnalyticsParameters)
    case flowVariationAssigned(AdaptyFlowVariationAssignedParameters)
    case onboardingVariationAssigned(AdaptyOnboardingVariationAssignedParameters)
    case onboardingScreenShowed(AdaptyUIOnboardingScreenShowedParameters)
    case сonsentToCollectingRefundData(AdaptyConsentToCollectingDataParameters)
    case refundPreference(AdaptyRefundPreferenceParameters)
    case setIntegrationIdentifiers(AdaptySetIntegrationIdentifiersParameters)
    case setExternalAttributionData(AdaptySetExternalAttributionDataParameters)
    case system(AdaptySystemEventParameters)
}

extension Event {
    var isLowPriority: Bool {
        switch self {
        case .system: true
        default: false
        }
    }
}

extension Event: Encodable {
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Event.CodingKeys.self)
        switch self {
        case .appOpened:
            break
        case let .flowShowed(value):
            try value.encode(to: encoder)
        case let .flowAnalytics(value):
            try value.encode(to: encoder)
        case let .flowVariationAssigned(value):
            try value.encode(to: encoder)
        case let .onboardingVariationAssigned(value):
            try value.encode(to: encoder)
        case let .onboardingScreenShowed(value):
            try value.encode(to: encoder)
        case let .сonsentToCollectingRefundData(value):
            try value.encode(to: encoder)
        case let .refundPreference(value):
            try value.encode(to: encoder)
        case let .setIntegrationIdentifiers(value):
            try value.encode(to: encoder)
        case let .setExternalAttributionData(value):
            try value.encode(to: encoder)
        case let .system(value):
            let data = try Event.encoder.encode(value)
            let string = String(decoding: data, as: UTF8.self)
            try container.encode(string, forKey: .customData)
        }
    }
}
