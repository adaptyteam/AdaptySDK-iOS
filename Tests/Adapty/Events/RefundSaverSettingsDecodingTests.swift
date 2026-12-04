//
//  RefundSaverSettingsDecodingTests.swift
//  AdaptyTests
//

@testable import Adapty
import Foundation
import Testing

@Suite("Refund Saver settings coding")
struct RefundSaverSettingsDecodingTests {
    /// `consent` is a raw JSON value (`true`, `false`, `null`); `nil` omits the key.
    private func decode(
        consent: String? = "null",
        appDefault: Bool = true,
        preference: String = "no_preference"
    ) throws -> AdaptyRefundSaverSettings {
        let consentField = consent.map { #""collecting_refund_data_consent":\#($0),"# } ?? ""
        let json = #"{\#(consentField)"collecting_refund_data_default":\#(appDefault),"refund_preference":"\#(preference)"}"#
        return try JSONDecoder().decode(AdaptyRefundSaverSettings.self, from: Data(json.utf8))
    }

    @Test("Consent maps to Bool?", arguments: [
        ("true" as String?, true as Bool?),
        ("false", false),
        ("null", nil),
        (nil, nil),
    ])
    func consent(value: String?, expected: Bool?) throws {
        #expect(try decode(consent: value).collectingRefundDataConsent == expected)
    }

    @Test("App default consent is decoded", arguments: [true, false])
    func appDefault(value: Bool) throws {
        #expect(try decode(appDefault: value).appDefaultCollectingRefundDataConsent == value)
    }

    @Test("Missing app default consent fails decoding")
    func missingAppDefault() {
        let json = #"{"collecting_refund_data_consent":null,"refund_preference":"grant"}"#
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(AdaptyRefundSaverSettings.self, from: Data(json.utf8))
        }
    }

    @Test("Refund preference maps to AdaptyRefundPreference", arguments: [
        ("grant", AdaptyRefundPreference.grant),
        ("decline", .decline),
        ("no_preference", .noPreference),
        ("grant_prorated", .grantProrated),
        ("maybe", AdaptyRefundPreference(rawValue: "maybe")),
    ])
    func preference(value: String, expected: AdaptyRefundPreference) throws {
        let preference = try decode(preference: value).refundPreference
        #expect(preference == expected)
        #expect(preference.rawValue == value)
    }

    @Test("Encoding round-trips", arguments: [
        ("true", false, "grant"),
        ("false", true, "grant_prorated"),
        ("null", true, "no_preference"),
    ])
    func roundTrip(consent: String, appDefault: Bool, preference: String) throws {
        let settings = try decode(consent: consent, appDefault: appDefault, preference: preference)
        let decoded = try JSONDecoder().decode(AdaptyRefundSaverSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
    }
}
