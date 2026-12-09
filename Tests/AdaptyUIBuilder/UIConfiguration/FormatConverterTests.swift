//
//  FormatConverterTests.swift
//  AdaptyTests
//

@testable import AdaptyUIBuilder
import Foundation
import Testing

/// Converters with a printf `format` and `date_time`: the output must stay as before the `pattern` work.
@Suite("Format and date time converters")
struct FormatConverterTests {
    /// 2026-06-15 12:00 UTC: the same calendar day in every time zone from UTC-11 to UTC+11.
    private static let midday: Double = 1_781_524_800_000

    private func decode<T: Decodable>(_: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    @Test("percent format gets the clamped value times 100", arguments: [
        ("{}", 0.256, "en_US", "25"),
        (#"{"format":"%d"}"#, 0.256, "en_US", "25"),
        (#"{"format":"%.1f"}"#, 0.256, "en_US", "25.6"),
        (#"{"format":"%.1f"}"#, 0.256, "de_DE", "25,6"),
        (#"{"format":"%d"}"#, 1.7, "en_US", "100"),
        (#"{"format":"%d"}"#, -0.5, "en_US", "0"),
        (#"{"format":"%03d"}"#, 0.05, "en_US", "005"),
    ])
    func percent(json: String, value: Double, locale: String, expected: String) throws {
        let converter = try decode(Schema.PercentConverter.self, json)
        #expect(converter.applyLocale(Locale(identifier: locale)).toString(value) == expected)
    }

    @Test("number format takes the decimal separator from the locale", arguments: [
        (#"{"format":"%.2f"}"#, 1.5, "de_DE", "1,50"),
        (#"{"format":"%.2f"}"#, 1.5, "fr_FR", "1,50"),
        (#"{"format":"%d"}"#, 1_234_567, "de_DE", "1234567"),
    ])
    func numberSeparator(json: String, value: Double, locale: String, expected: String) throws {
        let converter = try decode(Schema.NumberConverter.self, json)
        #expect(converter.applyLocale(Locale(identifier: locale)).toString(value) == expected)
    }

    @Test("date time converter", arguments: [
        (#"{"format":"yyyy-MM-dd"}"#, "en_US", "2026-06-15"),
        (#"{"format":"d MMMM yyyy"}"#, "de_DE", "15 Juni 2026"),
        (#"{"date_style":"long"}"#, "en_US", "June 15, 2026"),
        (#"{"date_style":"long"}"#, "de_DE", "15. Juni 2026"),
        (#"{"date_style":"short"}"#, "en_US", "6/15/26"),
        ("{}", "en_US", ""),
    ])
    func dateTime(json: String, locale: String, expected: String) throws {
        let converter = try decode(Schema.DateTimeConverter.self, json).applyLocale(Locale(identifier: locale))
        #expect(converter.toString(NSNumber(value: Self.midday)) == expected)
        #expect(converter.toString(Date(timeIntervalSince1970: Self.midday / 1000)) == expected)
    }

    @Test("date time converter ignores what is not a date or a number")
    func dateTimeNonDate() throws {
        let converter = try decode(Schema.DateTimeConverter.self, #"{"format":"yyyy"}"#).applyLocale(Locale(identifier: "en_US"))
        #expect(converter.toString(true) == nil)
        #expect(converter.toString("2026") == nil)
    }
}
