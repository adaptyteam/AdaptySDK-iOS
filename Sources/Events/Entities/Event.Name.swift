//
//  Event.Name.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 07.10.2022.
//

import Foundation

extension Event {
    static var defaultBlackList: Set<String> {
        Set([Name.system.rawValue])
    }

    private enum Name: String, Sendable, Hashable {
        case appOpened = "app_opened"
        case flowAnalytics = "flow_event"
        case flowShowed = "flow_showed"

        case system = "system_log"
        case flowVariationAssigned = "flow_variation_assigned"
        case onboardingVariationAssigned = "onboarding_variation_assigned"
        case onboardingScreenShowed = "new_onboarding_screen_showed"

        case profileRefundSaverSettings = "profile_refund_saver_settings"
        case setIntegrationIdentifiers = "set_integration_identifiers"
        case setExternalAttributionData = "set_attribution_data"
    }

    var name: String {
        let name: Name =
            switch self {
            case .appOpened:
                .appOpened
            case .flowShowed:
                .flowShowed
            case .flowAnalytics:
                .flowAnalytics
            case .system:
                .system
            case .flowVariationAssigned:
                .flowVariationAssigned
            case .onboardingVariationAssigned:
                .onboardingVariationAssigned
            case .onboardingScreenShowed:
                .onboardingScreenShowed
            case .сonsentToCollectingRefundData:
                .profileRefundSaverSettings
            case .refundPreference:
                .profileRefundSaverSettings
            case .setIntegrationIdentifiers:
                .setIntegrationIdentifiers
            case .setExternalAttributionData:
                .setExternalAttributionData
            }

        return name.rawValue
    }
}
