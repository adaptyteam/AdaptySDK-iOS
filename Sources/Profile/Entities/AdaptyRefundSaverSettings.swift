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

public enum AdaptyRefundPreference: Sendable, Hashable {
    case noPreference
    case grant
    case decline
    case unknown(String)
}

extension AdaptyRefundPreference: RawRepresentable, Codable {
    enum Constants {
        static let grant = "grant"
        static let decline = "decline"
        static let noPreference = "no_preference"
//        static let grantProrated = "grant_prorated"
    }

    public init?(rawValue: String) {
        self = switch rawValue {
        case Constants.noPreference: .noPreference
        case Constants.grant: .grant
        case Constants.decline: .decline
        default: .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .noPreference:  Constants.noPreference
        case .grant:  Constants.grant
        case .decline:  Constants.decline
        case let .unknown(rawValue): rawValue
        }
    }
}

extension AdaptyRefundSaverSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case collectingRefundDataConsent = "collecting_refund_data_consent"
        case appDefaultCollectingRefundDataConsent = "collecting_refund_data_default"
        case refundPreference = "refund_preference"
    }
}
