//
//  IntegerFormatConverterTests.swift
//  AdaptyTests
//

@testable import AdaptyUIBuilder
import Foundation
import Testing

/// `%d` in `String(format:)` reads only 32 bits; values past 2^31 must still come out right.
@Suite("Integer format converters")
struct IntegerFormatConverterTests {
    private let locale = Locale(identifier: "en_US")

    private func decode<T: Decodable>(_: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    @Test("Long length is added once", arguments: [
        ("%d", "%ld"),
        ("%05d", "%05ld"),
        ("%.2d", "%.2ld"),
        ("%ld", "%ld"),
        ("%lld", "%lld"),
        ("%.2f", "%.2f"),
    ])
    func withLongLength(format: String, expected: String) {
        #expect(format.withLongLength == expected)
    }

    @Test("Number converter keeps values past 32 bits", arguments: [
        (#"{"format":"%d"}"#, 3_000_000_000 as any Sendable, "3000000000"),
        (#"{"format":"%d"}"#, UInt(3_000_000_000) as any Sendable, "3000000000"),
        (#"{"format":"%d"}"#, NSNumber(value: 3_000_000_000) as any Sendable, "3000000000"),
        (#"{"format":"%d"}"#, 3_000_000_000.7 as any Sendable, "3000000000"),
        (#"{"format":"%d"}"#, -3_000_000_000 as any Sendable, "-3000000000"),
        (#"{"format":"%012d"}"#, 3_000_000_000 as any Sendable, "003000000000"),
        (#"{"format":"%+d"}"#, 5 as any Sendable, "+5"),
        ("{}", 3_000_000_000 as any Sendable, "3000000000"),
        (#"{"format":"%.2f"}"#, 1.5 as any Sendable, "1.50"),
    ])
    func number(json: String, value: any Sendable, expected: String) throws {
        let converter = try decode(Schema.NumberConverter.self, json)
        #expect(converter.toString(value, locale: locale) == expected)
    }

    @Test("Total milliseconds timer past 24.8 days", arguments: [
        #"{"converter":"total_milliseconds","format":"%d"}"#,
        #"{"converter":"total_milliseconds"}"#,
    ])
    func totalMilliseconds(json: String) throws {
        let converter = try decode(Schema.TimerConverter.self, json)
        #expect(converter.toString(NSNumber(value: 30.0 * 86400), locale: locale) == "2592000000")
    }

    @Test("Legacy total milliseconds timer tag past 24.8 days")
    func legacyTotalMilliseconds() throws {
        let converter = try #require(Schema.RichText.Item.legacyConverterFromTimer(tag: "TIMER_Total_Milliseconds_0"))
        #expect(converter.toString(NSNumber(value: 30.0 * 86400), locale: locale) == "2592000000")
    }

    @Test("Legacy two digit hours timer tag")
    func legacyHours() throws {
        let converter = try #require(Schema.RichText.Item.legacyConverterFromTimer(tag: "TIMER_hh"))
        #expect(converter.toString(NSNumber(value: 5.0 * 3600), locale: locale) == "05")
    }
}
