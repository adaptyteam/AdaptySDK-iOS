//
//  AdaptyProfile+UIBuilder.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 11.12.2026.
//

import AdaptyUIBuilder
import Foundation

package extension AdaptyProfile {
    func asUIBuilderProfile() -> VC.ProfileVariables {
        .init(
            virtualCurrencies: virtualCurrencies.mapValues(\.available)
        )
    }
}
