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
        guard profile != lastProfile else {
            Log.ui.verbose("profile \(profile.profileId) unchanged, not passed to flows")
            return
        }
        lastProfile = profile
        let virtualCurrencies = profile.virtualCurrencies.mapValues { Int(clamping: $0.available) }
        Log.ui.verbose("profile \(profile.profileId) passed to flows, virtual currencies: \(virtualCurrencies.sortedLogDescription)")
        AdaptyUIBuilder.profileDidChange(virtualCurrencies: virtualCurrencies)
    }
}

extension AdaptyUIProfileState: AdaptyInternalDelegate {
    package func didLoadLatestProfile(_ profile: AdaptyProfile) {
        AdaptyUI.didLoadProfile(profile)
    }
}
