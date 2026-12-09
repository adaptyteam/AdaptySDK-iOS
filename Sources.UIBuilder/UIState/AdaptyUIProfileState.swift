//
//  AdaptyUIProfileState.swift
//  AdaptyUIBuilder
//
//  Created by Alexey Goncharov on 07.12.2026.
//

import Combine
import Foundation

/// The user profile data shared by all flows: virtual currency balances for tags
/// and JS getters, and the `profileDidChange` signal for flow scripts.
package final class AdaptyUIProfileState: @unchecked Sendable {
    package static let shared = AdaptyUIProfileState()

    private let lock = NSLock()
    private var _virtualCurrencies: [String: Int]?

    /// Available balances keyed by virtual currency id, `nil` while unknown.
    /// Locked: JS getters read it outside of `MainActor`.
    var virtualCurrencies: [String: Int]? {
        lock.withLock { _virtualCurrencies }
    }

    /// Fires after `virtualCurrencies` is updated, on every new profile: flows redraw
    /// and send `profileDidChange` to their scripts.
    let profileDidChange = PassthroughSubject<Void, Never>()

    @MainActor
    func update(virtualCurrencies: [String: Int]?) {
        if virtualCurrencies != self.virtualCurrencies {
            Log.ui.verbose("virtual currencies updated: \(virtualCurrencies?.sortedLogDescription ?? "unknown")")
            lock.withLock { _virtualCurrencies = virtualCurrencies }
        } else {
            Log.ui.verbose("virtual currencies unchanged")
        }
        profileDidChange.send()
    }
}

package extension Dictionary where Key == String {
    /// `[A: 1, B: 2]` with keys sorted, so logs of two runs diff cleanly.
    var sortedLogDescription: String {
        "[" + sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ") + "]"
    }
}

package extension AdaptyUIBuilder {
    /// The user profile has changed: updates the virtual currency balances
    /// (`nil` means unknown) and sends `profileDidChange` to every flow script.
    @MainActor
    static func profileDidChange(virtualCurrencies: [String: Int]?) {
        AdaptyUIProfileState.shared.update(virtualCurrencies: virtualCurrencies)
    }
}
