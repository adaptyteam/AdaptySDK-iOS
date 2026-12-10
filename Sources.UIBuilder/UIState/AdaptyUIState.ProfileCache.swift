//
//  AdaptyUIState.ProfileCache.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 11.12.2026.
//

import Foundation

extension AdaptyUIState {
    final class ProfileCache: @unchecked Sendable {
        private let lock = NSLock()
        private var _profile: VC.ProfileVariables?

        init(_ profile: VC.ProfileVariables? = nil) {
            _profile = profile
        }

        var virtualCurrencies: [String: UInt]? {
            lock.withLock { _profile?.virtualCurrencies }
        }

        func virtualCurrencieAvailable(for currency: String) -> UInt? {
            lock.withLock { _profile?.virtualCurrencies[currency] }
        }

        @discardableResult
        func update(_ profile: VC.ProfileVariables) -> Bool {
            lock.withLock {
                guard profile != _profile else { return false }
                _profile = profile
                return true
            }
        }
    }
}
