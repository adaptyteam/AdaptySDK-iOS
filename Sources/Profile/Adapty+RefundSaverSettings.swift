//
//  Adapty+RefundSaverSettings.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 03.12.2026.
//

import Foundation

extension Adapty {
    /// Call this method to update the current user's refund data consent.
    ///
    /// Read more on the [Adapty Documentation](https://adapty.io/docs/refund-saver#obtain-user-consent)
    ///
    /// - Parameters:
    ///   - consent: `Bool` value whether user gave the consent or not.
    /// - Throws: An ``AdaptyError`` object
    public nonisolated static func updateCollectingRefundDataConsent(_ consent: Bool) async throws(AdaptyError) {
        let now = Date()
        try await withActivatedSDK(methodName: .updateCollectingRefundDataConsent) { _ throws(AdaptyError) in
            try await trackEvent(
                .сonsentToCollectingRefundData(.init(consent: consent)),
                date: now
            )
        }
    }

    /// Call this method to set the refund preference individually for current user.
    ///
    /// Read more on the [Adapty Documentation](https://adapty.io/docs/refund-saver#set-refund-behavior-for-a-specific-user-in-the-dashboard)
    ///
    /// - Parameters:
    ///   - refundPreference: ``AdaptyRefundPreference`` value.
    /// - Throws: An ``AdaptyError`` object
    public nonisolated static func updateRefundPreference(_ refundPreference: AdaptyRefundPreference) async throws(AdaptyError) {
        let now = Date()
        try await withActivatedSDK(methodName: .updateRefundPreference) { _ throws(AdaptyError) in
            try await trackEvent(
                .refundPreference(.init(refundPreference: refundPreference)),
                date: now
            )
        }
    }

    /// Fetches the current user's Refund Saver settings as they are stored on the Adapty server.
    ///
    /// Values sent with ``updateCollectingRefundDataConsent(_:)`` and ``updateRefundPreference(_:)``
    /// reach the server with a delay (up to about 15 minutes), so recent updates may not be reflected yet.
    ///
    /// - Returns: The ``AdaptyRefundSaverSettings`` object.
    /// - Throws: An ``AdaptyError`` object.
    public nonisolated static func getServerRefundSaverSettings() async throws(AdaptyError) -> AdaptyRefundSaverSettings {
        try await withActivatedSDK(methodName: .getServerRefundSaverSettings) { sdk throws(AdaptyError) in
            try await sdk.fetchRefundSaverSettings()
        }
    }

    func fetchRefundSaverSettings() async throws(AdaptyError) -> AdaptyRefundSaverSettings {
        let userId = try await createdProfileManager.userId

        do {
            return try await httpSession.fetchRefundSaverSettings(userId: userId)
        } catch {
            throw error.asAdaptyError
        }
    }
}
