//
//  AdaptyUI+Profile.swift
//  AdaptyUI
//
//  Created by Alexey Goncharov on 07.12.2026.
//

import Adapty
import AdaptyUIBuilder

@MainActor
extension AdaptyUI {
    private static var lastProfile: AdaptyProfile?

    /// Passes a newer profile to the flows: virtual currency balances and the `profileDidChange` script event.
    static func didLoadProfile(_ profile: AdaptyProfile) {
        guard profile != lastProfile else { return }
        lastProfile = profile
        AdaptyUIBuilder.profileDidChange(
            virtualCurrencies: profile.virtualCurrencies.mapValues { Int(clamping: $0.available) }
        )
    }
}

extension AdaptyUIProfileState: AdaptyInternalDelegate {
    package func didLoadLatestProfile(_ profile: AdaptyProfile) {
        AdaptyUI.didLoadProfile(profile)
    }
}
