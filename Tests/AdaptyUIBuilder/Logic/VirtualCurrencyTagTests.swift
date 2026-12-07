//
//  VirtualCurrencyTagTests.swift
//  AdaptyTests
//

@testable import AdaptyUIBuilder
import Foundation
import Testing

@Suite("VirtualCurrencyTag")
@MainActor
struct VirtualCurrencyTagTests {
    /// Every test that touches the shared profile state sets these same balances.
    static let balances = ["COINS": 100_500, "GEMS": 7]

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

    @Test("A profile update reaches started flow scripts after the balances are updated")
    func profileDidChangeEvent() {
        let script = """
        globalThis.seen = 0;
        globalThis.handleSDKEvent = function(event) {
            if (event.name === 'profileDidChange') seen = SDK.getVirtualCurrencyBalance({ currency: 'GEMS' }).available;
        };
        """
        let started = AdaptyUIState(configuration: Self.configuration(scripts: [script]))
        started.startOnce()
        let notStarted = AdaptyUIState(configuration: Self.configuration(scripts: [script]))

        AdaptyUIBuilder.profileDidChange(virtualCurrencies: Self.balances)

        #expect(started.debug(path: "seen") == "seen: 7")
        #expect(notStarted.debug(path: "seen") != "seen: 7")
    }

    private static func configuration(scripts: [String]) -> AdaptyUIConfiguration {
        AdaptyUIConfiguration(
            formatVersion: "5.2.1",
            id: "virtual-currency-test",
            localizationId: "en",
            locale: Locale(identifier: "en"),
            isRightToLeft: false,
            environment: .init(
                sdkVersion: "test", osName: "test", osVersion: "test", deviceModel: "test",
                appBundleId: nil, appVersion: nil, appBuild: nil, appCurrentLocale: nil,
                userLocales: [], userUses24HourClock: true,
                flow: .init(placementId: "test", variationId: "test", variationName: nil, abTestName: "test", name: "test", products: [])
            ),
            assets: [:], strings: [:], navigators: [:], screens: [:], scripts: scripts,
            showPurchaseLoader: false, showRestoreLoader: false,
            legacySelectedProducts: nil
        )
    }
}
