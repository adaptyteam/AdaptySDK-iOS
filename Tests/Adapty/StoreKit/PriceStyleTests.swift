//
//  PriceStyleTests.swift
//  AdaptyTests
//

@testable import Adapty
import Foundation
import Testing

@Suite("Price style from displayPrice", .serialized)
struct PriceStyleTests {
    /// Storefronts whose `displayPrice` cannot be reproduced; the SDK formats them with `priceFormatStyle`.
    static let fallbackStorefronts: Set<String> = [
        "ID", // Rp 19ribu: the amount in thousands, written with a word
    ]

    static let styled = PriceFixtures.all.filter { !fallbackStorefronts.contains($0.storefront) }

    /// Amounts derived from a price: per day, per week, per month, per year, an offer price, a free trial.
    static func derivedValues(of price: Decimal) -> [Decimal] {
        [price / 30, price / 7, price / 12, price * 12, price / 3, price * 1000, 0, Decimal(string: "0.005")!]
    }

    @Test("Only the listed storefronts fall back", arguments: PriceFixtures.all)
    func fallback(fixture: PriceFixture) {
        let priceStyle = AdaptyPriceStyle(displayPrice: fixture.displayPrice, price: fixture.price, style: fixture.style)
        #expect((priceStyle == nil) == Self.fallbackStorefronts.contains(fixture.storefront))
    }

    @Test("The price written by the style is displayPrice", arguments: styled)
    func selfCheck(fixture: PriceFixture) throws {
        let priceStyle = try #require(AdaptyPriceStyle(displayPrice: fixture.displayPrice, price: fixture.price, style: fixture.style))
        #expect(priceStyle.format(fixture.price) == fixture.displayPrice)
    }

    /// The property the style rests on: in one storefront the App Store writes every price like the
    /// product's `displayPrice`, so the product's style writes offers, billing plans and commitments
    /// exactly as StoreKit does.
    @Test(
        "Offers, billing plans and commitments are written the way StoreKit writes them",
        arguments: PriceFixtures.allDevice.filter { !$0.derived.isEmpty && !fallbackStorefronts.contains($0.product.storefront) }
    )
    func derivedPrices(fixture: DevicePriceFixture) throws {
        let product = fixture.product
        let priceStyle = try #require(AdaptyPriceStyle(displayPrice: product.displayPrice, price: product.price, style: product.style))
        for derived in fixture.derived {
            #expect(priceStyle.format(derived.price) == derived.displayPrice)
        }
    }

    @Test("Everything around the number is taken from displayPrice", arguments: styled)
    func currencyText(fixture: PriceFixture) throws {
        let priceStyle = try #require(AdaptyPriceStyle(displayPrice: fixture.displayPrice, price: fixture.price, style: fixture.style))
        let expected = Self.split(fixture.displayPrice)
        for value in Self.derivedValues(of: fixture.price) {
            let actual = Self.split(priceStyle.format(value))
            #expect(actual.prefix == expected.prefix && actual.suffix == expected.suffix, "\(value)")
        }
    }

    @Test("The number reads back as the rounded value", arguments: styled)
    func number(fixture: PriceFixture) throws {
        let priceStyle = try #require(AdaptyPriceStyle(displayPrice: fixture.displayPrice, price: fixture.price, style: fixture.style))
        for value in Self.derivedValues(of: fixture.price) {
            let parts = priceStyle.amountParts(value)
            let digits = parts.fraction?.count ?? 0
            if let fractionDigits = priceStyle.fractionDigits {
                #expect(digits == fractionDigits, "\(value)")
            }

            let integer = parts.integer.filter(\.isNumber)
            let read = Decimal(string: Self.ascii(integer + (parts.fraction.map { "." + $0 } ?? "")), locale: Locale(identifier: "en_US_POSIX"))
            var rounded = Decimal(), source = value
            NSDecimalRound(&rounded, &source, digits, .bankers)
            #expect(read == rounded, "\(value) → \(parts.amount)")
        }
    }

    @Test("Digits come from one numbering system, the one of displayPrice", arguments: styled)
    func numberingSystem(fixture: PriceFixture) throws {
        let priceStyle = try #require(AdaptyPriceStyle(displayPrice: fixture.displayPrice, price: fixture.price, style: fixture.style))
        let expected = Set(Self.zeros(fixture.displayPrice))
        for value in Self.derivedValues(of: fixture.price) {
            #expect(Set(Self.zeros(priceStyle.format(value))) == expected, "\(value)")
        }
    }

    /// Digits of different numbering systems in one price, or characters that are numbers but not
    /// decimal digits: the style cannot read them and falls back.
    @Test("A price it cannot read falls back", arguments: [
        ("١٢.3 ر.س", "12.3"), // Arabic-Indic digits, then an ASCII one
        ("3١٢", "312"), // ASCII, then Arabic-Indic
        ("١٢.३", "12.3"), // Arabic-Indic, then Devanagari
        ("¥1万", "10000"), // a CJK number that is not a digit
        ("兆", "1000000000000"), // a CJK number above UInt32, no digit at all
        ("①1", "11"), // a circled digit
    ])
    func unreadable(displayPrice: String, price: String) {
        let style = Decimal.FormatStyle.Currency(code: "USD", locale: Locale(identifier: "en_US"))
        #expect(AdaptyPriceStyle(displayPrice: displayPrice, price: Decimal(string: price)!, style: style) == nil)
    }

    /// The text before the first digit and after the last one.
    static func split(_ string: String) -> (prefix: Substring, suffix: Substring) {
        let first = string.firstIndex(where: \.isNumber)!
        let last = string.lastIndex(where: \.isNumber)!
        return (string[..<first], string[string.index(after: last)...])
    }

    /// The zero digit of every digit in the string.
    static func zeros(_ string: String) -> [UInt32] {
        string.unicodeScalars.compactMap { scalar in
            scalar.properties.numericType == .decimal ? scalar.value - UInt32(scalar.properties.numericValue!) : nil
        }
    }

    static func ascii(_ string: String) -> String {
        String(String.UnicodeScalarView(string.unicodeScalars.map { scalar in
            scalar.properties.numericType == .decimal ? Unicode.Scalar(48 + UInt32(scalar.properties.numericValue!))! : scalar
        }))
    }
}
