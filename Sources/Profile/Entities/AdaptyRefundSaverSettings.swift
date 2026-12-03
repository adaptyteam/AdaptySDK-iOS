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
    public let collectingRefundDataConsent: Bool?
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
        case refundPreference = "refund_preference"
    }

    private enum Constants {
        static let granted = "granted"
        static let denied = "denied"
        static let notDetermined = "not_determined"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        collectingRefundDataConsent = switch try container.decode(String.self, forKey: .collectingRefundDataConsent) {
        case Constants.granted: true
        case Constants.denied: false
        default: nil
        }

        refundPreference = try container.decode(AdaptyRefundPreference.self, forKey: .refundPreference)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        switch collectingRefundDataConsent {
        case .some(true):
            try container.encode(Constants.granted, forKey: .collectingRefundDataConsent)
        case .some(false):
            try container.encode(Constants.denied, forKey: .collectingRefundDataConsent)
        case .none:
            try container.encode(Constants.notDetermined, forKey: .collectingRefundDataConsent)
        }

        try container.encode(refundPreference, forKey: .refundPreference)
    }
}
