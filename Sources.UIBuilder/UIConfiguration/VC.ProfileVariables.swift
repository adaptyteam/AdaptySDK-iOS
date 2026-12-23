//
//  VC.ProfileVariables.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 11.12.2026.
//

import Foundation

package extension VC {
    struct ProfileVariables: Sendable, Equatable {
        let virtualCurrencies: [String: UInt]

        package init(
            virtualCurrencies: [String: UInt]
        ) {
            self.virtualCurrencies = virtualCurrencies
        }
    }
}
