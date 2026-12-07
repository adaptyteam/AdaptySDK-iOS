//
//  VirtualCurrencyTagTests.swift
//  AdaptyTests
//

@testable import AdaptyUIBuilder
import Testing

@Suite("VirtualCurrencyTag")
struct VirtualCurrencyTagTests {
    @Test("Parses currency id and field", arguments: [
        ("ADAPTY_VC_COINS:AVAILABLE", "COINS"),
        ("ADAPTY_VC_SUPER_GEMS:AVAILABLE", "SUPER_GEMS"),
        ("ADAPTY_VC_A:B:AVAILABLE", "A:B"),
    ])
    func parses(tag: String, currency: String) throws {
        let parsed = try #require(VirtualCurrencyTag(tag))
        #expect(parsed.currency == currency)
        #expect(parsed.field == .available)
    }

    @Test("Rejects tags that are not a virtual currency balance", arguments: [
        "PRICE",
        "ADAPTY_VC_COINS",
        "ADAPTY_VC_:AVAILABLE",
        "ADAPTY_VC_COINS:",
        "ADAPTY_VC_COINS:available",
        "ADAPTY_VC_COINS:FROZEN",
        "VC_COINS:AVAILABLE",
    ])
    func rejects(tag: String) {
        #expect(VirtualCurrencyTag(tag) == nil)
    }
}
