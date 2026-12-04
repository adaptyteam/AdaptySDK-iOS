//
//  AdaptyRefundSaverSettings.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 03.12.2026.
//

import Foundation

/// Refund Saver settings of the current user as stored on the Adapty server.
public struct AdaptyRefundSaverSettings: Sendable, Hashable {
    /// `true` if the user gave the consent, `false` if denied, `nil` if it was never set.
    /// When `nil`, Adapty uses ``appDefaultCollectingRefundDataConsent``.
    public let collectingRefundDataConsent: Bool?
    /// The consent value set for the app in the Adapty Dashboard.
    /// Adapty uses it for users whose ``collectingRefundDataConsent`` is `nil`.
    public let appDefaultCollectingRefundDataConsent: Bool
    /// ``AdaptyRefundPreference/noPreference`` if it was never set.
    public let refundPreference: AdaptyRefundPreference
}

/// Refund preference sent to the server and returned by it.
///
/// Any server-supported value can be created with ``init(rawValue:)``,
/// including values added after this SDK version was released.
public struct AdaptyRefundPreference: RawRepresentable, Sendable, Hashable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let noPreference = Self(rawValue: "no_preference")
    public static let grant = Self(rawValue: "grant")
    public static let decline = Self(rawValue: "decline")
    public static let grantProrated = Self(rawValue: "grant_prorated")
}

extension AdaptyRefundPreference: Codable {}

extension AdaptyRefundSaverSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case collectingRefundDataConsent = "collecting_refund_data_consent"
        case appDefaultCollectingRefundDataConsent = "collecting_refund_data_default"
        case refundPreference = "refund_preference"
    }
}
