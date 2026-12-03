//
//  RefundSaverSettingsDecodingTests.swift
//  AdaptyTests
//

@testable import Adapty
import Foundation
import Testing

@Suite("Refund Saver settings coding")
struct RefundSaverSettingsDecodingTests {
    private func decode(consent: String, preference: String) throws -> AdaptyRefundSaverSettings {
        let json = #"{"collecting_refund_data_consent":"\#(consent)","refund_preference":"\#(preference)"}"#
        return try JSONDecoder().decode(AdaptyRefundSaverSettings.self, from: Data(json.utf8))
    }

    @Test("Consent maps to Bool?", arguments: [
        ("granted", true as Bool?),
        ("denied", false),
        ("not_determined", nil),
        ("maybe", nil),
    ])
    func consent(value: String, expected: Bool?) throws {
        #expect(try decode(consent: value, preference: "no_preference").collectingRefundDataConsent == expected)
    }

    @Test("Refund preference maps to AdaptyRefundPreference", arguments: [
        ("grant", AdaptyRefundPreference.grant),
        ("decline", .decline),
        ("no_preference", .noPreference),
        ("grant_prorated", .unknown("grant_prorated")),
        ("maybe", .unknown("maybe")),
    ])
    func preference(value: String, expected: AdaptyRefundPreference) throws {
        let preference = try decode(consent: "not_determined", preference: value).refundPreference
        #expect(preference == expected)
        #expect(preference.rawValue == value)
    }

    @Test("Encoding round-trips", arguments: [
        ("granted", "grant"),
        ("denied", "grant_prorated"),
        ("not_determined", "no_preference"),
    ])
    func roundTrip(consent: String, preference: String) throws {
        let settings = try decode(consent: consent, preference: preference)
        let decoded = try JSONDecoder().decode(AdaptyRefundSaverSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
    }
}
