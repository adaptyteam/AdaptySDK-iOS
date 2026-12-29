//
//  PricePerPeriodTests.swift
//  AdaptyTests
//

@testable import Adapty
import Foundation
import Testing

/// `PRICE_PER_*` and `OFFER_PRICE_PER_*`: the price normalized to one unit and rounded up,
/// so the price shown per period is never below the real one.
@Suite("Price per period")
struct PricePerPeriodTests {
    private static func decimal(_ string: String) -> Decimal {
        Decimal(string: string, locale: Locale(identifier: "en_US_POSIX"))!
    }

    private static func style(_ displayPrice: String, _ price: String, _ currency: String, _ locale: String) -> AdaptyPriceStyle? {
        AdaptyPriceStyle(displayPrice: displayPrice, price: decimal(price), style: .init(code: currency, locale: Locale(identifier: locale)))
    }

    private static let usd = style("$6.99", "6.99", "USD", "en_US@currency=USD")!

    @Test("The price is divided exactly, without Double", arguments: [
        ("30", AdaptySubscriptionPeriod(1, .month), AdaptySubscriptionPeriod.Unit.week, "7"),
        ("1", AdaptySubscriptionPeriod(1, .day), .week, "7"),
        ("119.88", AdaptySubscriptionPeriod(1, .year), .month, "9.99"),
        ("42.99", AdaptySubscriptionPeriod(1, .year), .month, "3.5825"),
        ("364", AdaptySubscriptionPeriod(2, .week), .day, "26"),
        ("365", AdaptySubscriptionPeriod(1, .year), .day, "1"),
        ("52", AdaptySubscriptionPeriod(1, .year), .week, "1"),
    ])
    func exact(price: String, period: AdaptySubscriptionPeriod, target: AdaptySubscriptionPeriod.Unit, expected: String) {
        #expect(period.price(Self.decimal(price), per: target) == Self.decimal(expected))
    }

    @Test("There is no price per period for an unknown or empty period")
    func noPrice() {
        #expect(AdaptySubscriptionPeriod(1, .unknown).price(10, per: .month) == nil)
        #expect(AdaptySubscriptionPeriod(1, .month).price(10, per: .unknown) == nil)
        #expect(AdaptySubscriptionPeriod(0, .month).price(10, per: .week) == nil)
        #expect(AdaptySubscriptionPeriod(1, .month).price(10, per: .week, repeatCount: 0) == nil)
    }

    @Test("Huge counts do not overflow")
    func hugeCounts() {
        #expect(AdaptySubscriptionPeriod(.max, .year).price(1, per: .day, repeatCount: .max) != nil)
    }

    @Test("The price per period is rounded up", arguments: [
        ("19.99", AdaptySubscriptionPeriod(3, .month), AdaptySubscriptionPeriod.Unit.week, 1, "$1.56"),
        ("42.99", AdaptySubscriptionPeriod(1, .year), .month, 1, "$3.59"),
        ("4.99", AdaptySubscriptionPeriod(1, .week), .month, 1, "$21.39"),
        ("19.99", AdaptySubscriptionPeriod(3, .month), .year, 1, "$79.96"),
        ("30", AdaptySubscriptionPeriod(1, .month), .week, 1, "$7.00"),
        ("1", AdaptySubscriptionPeriod(1, .day), .week, 1, "$7.00"),
        ("119.88", AdaptySubscriptionPeriod(1, .year), .month, 1, "$9.99"),
        // Pay up front: 3 months for 2.98, per month; to nearest it would be $0.99.
        ("2.98", AdaptySubscriptionPeriod(1, .month), .month, 3, "$1.00"),
        // Free trial.
        ("0", AdaptySubscriptionPeriod(1, .week), .month, 1, "$0.00"),
    ])
    func roundedUp(price: String, period: AdaptySubscriptionPeriod, target: AdaptySubscriptionPeriod.Unit, repeatCount: Int, expected: String) throws {
        let value = try #require(period.price(Self.decimal(price), per: target, repeatCount: repeatCount))
        #expect(Self.usd.format(value, rounding: .up) == expected)
    }

    @Test("A currency without fraction digits rounds up to a whole amount")
    func wholeCurrency() throws {
        let jpy = try #require(Self.style("¥1,300", "1300", "JPY", "ja_JP@currency=JPY"))
        let value = try #require(AdaptySubscriptionPeriod(3, .month).price(1000, per: .month))
        #expect(jpy.format(value, rounding: .up) == "¥334")
    }

    /// `₹ 40` has no fraction: whole amounts are written without one. An amount a bit above a whole
    /// one is not whole once rounded up.
    @Test("An amount just above a whole one keeps its fraction")
    func justAboveWhole() throws {
        let inr = try #require(Self.style("₹ 40", "40", "INR", "hi_IN@currency=INR"))
        #expect(inr.format(40, rounding: .up) == "₹ 40")
        #expect(inr.format(Self.decimal("40.001"), rounding: .up) == "₹ 40.01")
    }

    /// Offers, billing plans and commitments are written as StoreKit writes them, not rounded up.
    @Test("Other prices keep the default rounding")
    func defaultRounding() {
        // Banker's: to nearest it would be $3.59.
        #expect(Self.usd.format(Self.decimal("3.585")) == "$3.58")
    }

    /// What `PRICE_PER_*` prints: the storefront's style when `displayPrice` can be reproduced, `priceFormatStyle` otherwise.
    @Test("Both the storefront style and the fallback round up")
    func formatRoundedUp() throws {
        let usd = AdaptyPriceStyle.formatRoundedUp(
            Self.decimal("3.5825"),
            displayPrice: "$6.99",
            price: Self.decimal("6.99"),
            style: .init(code: "USD", locale: Locale(identifier: "en_US@currency=USD"))
        )
        #expect(usd == "$3.59")

        // `Rp 19ribu` cannot be reproduced; 19000 for 3 months is 6333.33 per month.
        let idr = try #require(AdaptySubscriptionPeriod(3, .month).price(19000, per: .month))
        let fallback = AdaptyPriceStyle.formatRoundedUp(
            idr,
            displayPrice: "Rp 19ribu",
            price: 19000,
            style: .init(code: "IDR", locale: Locale(identifier: "id_ID@currency=IDR"))
        )
        #expect(fallback.contains("6.334"), "\(fallback)")
    }
}
