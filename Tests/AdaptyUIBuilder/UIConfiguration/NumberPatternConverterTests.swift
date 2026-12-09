//
//  NumberPatternConverterTests.swift
//  AdaptyTests
//

@testable import AdaptyUIBuilder
import Foundation
import Testing

/// Converters with a Unicode LDML (UTS #35) `pattern` instead of a printf `format`.
@Suite("Number pattern converters")
struct NumberPatternConverterTests {
    private let enUS = Locale(identifier: "en_US")

    private func decode<T: Decodable>(_: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    @Test("number", arguments: [
        (##"{"pattern":"#,##0.##"}"##, 1_234_567.891 as any Sendable, "en_US", "1,234,567.89"),
        (##"{"pattern":"#,##0.##"}"##, 1_234_567.891 as any Sendable, "de_DE", "1.234.567,89"),
        (##"{"pattern":"#,##0"}"##, 3_000_000_000 as any Sendable, "en_US", "3,000,000,000"),
        (##"{"pattern":"#,##0"}"##, 9_007_199_254_740_993 as any Sendable, "en_US", "9,007,199,254,740,993"),
        (##"{"pattern":"#,##0"}"##, UInt.max as any Sendable, "en_US", "18,446,744,073,709,551,615"),
        (##"{"pattern":"#,##0.00;(#,##0.00)"}"##, -1234.5 as any Sendable, "en_US", "(1,234.50)"),
        (##"{"pattern":"#,##0.00;(#,##0.00)"}"##, 1234.5 as any Sendable, "en_US", "1,234.50"),
        (##"{"pattern":"#,##0.00;(#)"}"##, -1234.5 as any Sendable, "en_US", "(1,234.50)"),
        (##"{"pattern":"0.0;(00.000)"}"##, -1.25 as any Sendable, "en_US", "(1.2)"),
        (##"{"pattern":"0;0"}"##, -5 as any Sendable, "en_US", "5"),
        (##"{"pattern":"0;"}"##, -5 as any Sendable, "en_US", "-5"),
        (##"{"pattern":"+0"}"##, -5 as any Sendable, "en_US", "-+5"),
        (##"{"pattern":"+0;-0"}"##, -5 as any Sendable, "en_US", "-5"),
        (##"{"pattern":"0"}"##, -0.4 as any Sendable, "en_US", "-0"),
        (##"{"pattern":"0;(0)"}"##, -0.4 as any Sendable, "en_US", "(0)"),
        (##"{"pattern":"0;(0)","rounding":"floor"}"##, -2.5 as any Sendable, "en_US", "(3)"),
        (##"{"pattern":"0%;(0%)"}"##, 0.25 as any Sendable, "en_US", "25%"),
        (##"{"pattern":"0%;(0%)"}"##, -0.25 as any Sendable, "en_US", "(25%)"),
        (##"{"pattern":"00000"}"##, UInt(42) as any Sendable, "en_US", "00042"),
        (##"{"pattern":"#,##0","format":"%.2f"}"##, 1234 as any Sendable, "en_US", "1,234"),
        (##"{"pattern":"#,##0","format":"bad"}"##, 1234 as any Sendable, "en_US", "1,234"),
        (##"{"pattern":"0"}"##, 2.5 as any Sendable, "en_US", "2"),
        (##"{"pattern":"0","rounding":"half_up"}"##, 2.5 as any Sendable, "en_US", "3"),
        (##"{"pattern":"0","rounding":"floor"}"##, -2.5 as any Sendable, "en_US", "-3"),
        (##"{"pattern":"0","rounding":"ceiling"}"##, -2.5 as any Sendable, "en_US", "-2"),
    ])
    func number(json: String, value: any Sendable, locale: String, expected: String) throws {
        let converter = try decode(Schema.NumberConverter.self, json)
        #expect(converter.applyLocale(Locale(identifier: locale)).toString(value) == expected)
    }

    /// Rows of the «Примеры» table in the gallery docs (`docs/entities/Converters.adoc`, NumberPattern).
    @Test("documented examples", arguments: [
        (##"{"pattern":"#,##0.##"}"##, 1_234_567.891, "fr_FR", "1\u{202F}234\u{202F}567,89"),
        (##"{"pattern":"#,##0.##"}"##, 2, "en_US", "2"),
        (##"{"pattern":"0.00"}"##, 2, "en_US", "2.00"),
        (##"{"pattern":"#,##,##0"}"##, 12_345_678, "en_IN", "1,23,45,678"),
        (##"{"pattern":"@@#"}"##, 1234, "en_US", "1230"),
        (##"{"pattern":"#,##0.05"}"##, 1.234, "en_US", "1.25"),
        (##"{"pattern":"0.###E0"}"##, 12345, "en_US", "1.234E4"),
        (##"{"pattern":"0 'coins'"}"##, 1500, "en_US", "1500 coins"),
        (##"{"pattern":"0.0%"}"##, 0.256, "en_US", "25.6%"),
        (##"{"pattern":"0‰"}"##, 0.256, "en_US", "256‰"),
        (##"{"pattern":"#,##0.00"}"##, -1234.5, "en_US", "-1,234.50"),
        (##"{"pattern":"+#,##0;-#,##0"}"##, 5, "en_US", "+5"),
        (##"{"pattern":"#,##0.##"}"##, 1234.5, "ar_EG", "١٬٢٣٤٫٥"),
    ])
    func documented(json: String, value: Double, locale: String, expected: String) throws {
        let converter = try decode(Schema.NumberConverter.self, json)
        #expect(converter.applyLocale(Locale(identifier: locale)).toString(value) == expected)
    }

    /// The NumberRounding table in the gallery docs: pattern `0`, values 2.5, 3.5, -2.5.
    @Test("documented rounding modes", arguments: [
        ("half_even", ["2", "4", "-2"]),
        ("half_up", ["3", "4", "-3"]),
        ("half_down", ["2", "3", "-2"]),
        ("up", ["3", "4", "-3"]),
        ("down", ["2", "3", "-2"]),
        ("ceiling", ["3", "4", "-2"]),
        ("floor", ["2", "3", "-3"]),
    ])
    func rounding(mode: String, expected: [String]) throws {
        let converter = try decode(Schema.NumberConverter.self, ##"{"pattern":"0","rounding":"\##(mode)"}"##).applyLocale(enUS)
        #expect([2.5, 3.5, -2.5].map { converter.toString($0) } == expected)
    }

    @Test("percent passes 0..1 to the pattern", arguments: [
        (##"{"pattern":"0.#%"}"##, 0.256, "25.6%"),
        (##"{"pattern":"0.##"}"##, 0.256, "0.26"),
        (##"{"pattern":"0%"}"##, 1.7, "100%"),
        (##"{"pattern":"0%","rounding":"down"}"##, 0.259, "25%"),
        (##"{"pattern":"0.0%;(0.0%)"}"##, 0.256, "25.6%"),
    ])
    func percent(json: String, value: Double, expected: String) throws {
        let converter = try decode(Schema.PercentConverter.self, json)
        #expect(converter.applyLocale(enUS).toString(value) == expected)
    }

    /// The «PercentConverter или NumberConverter с `%` в шаблоне» table in the gallery docs.
    @Test("percent and number with the same pattern", arguments: [
        ("0.#%", 0.256, "25.6%", "25.6%"),
        ("0.#%", 0, "0%", "0%"),
        ("0.#%", 1, "100%", "100%"),
        ("0.#%", 1.7, "100%", "170%"),
        ("0.#%", -0.25, "0%", "-25%"),
        ("0.##", 0.256, "0.26", "0.26"),
    ])
    func percentVsNumber(pattern: String, value: Double, percent: String, number: String) throws {
        let json = ##"{"pattern":"\##(pattern)"}"##
        #expect(try decode(Schema.PercentConverter.self, json).applyLocale(enUS).toString(value) == percent)
        #expect(try decode(Schema.NumberConverter.self, json).applyLocale(enUS).toString(value) == number)
    }

    @Test("format: percent multiplies by 100, number does not")
    func percentVsNumberFormat() throws {
        let json = #"{"format":"%d"}"#
        #expect(try decode(Schema.PercentConverter.self, json).applyLocale(enUS).toString(0.256) == "25")
        #expect(try decode(Schema.NumberConverter.self, json).applyLocale(enUS).toString(0.256) == "0")
    }

    @Test("timers pass the truncated whole number", arguments: [
        (##"{"converter":"seconds","pattern":"00"}"##, 59.6, "59"),
        (##"{"converter":"total_seconds","pattern":"#,##0"}"##, 12345.9, "12,345"),
        (##"{"converter":"total_seconds","pattern":"@@"}"##, 12345.9, "12000"),
        (##"{"converter":"total_seconds","pattern":"@@","rounding":"up"}"##, 12345.9, "13000"),
        (##"{"converter":"centiseconds","pattern":"0"}"##, 1.07, "7"),
        (##"{"converter":"centiseconds"}"##, 1.07, "07"),
        (##"{"converter":"milliseconds"}"##, 1.25, "250"),
    ])
    func timer(json: String, value: Double, expected: String) throws {
        let converter = try decode(Schema.TimerConverter.self, json)
        #expect(converter.applyLocale(enUS).toString(NSNumber(value: value)) == expected)
    }

    @Test("timer digits follow the locale")
    func timerDigits() throws {
        let converter = try decode(Schema.TimerConverter.self, ##"{"converter":"seconds","pattern":"00"}"##)
        #expect(converter.applyLocale(Locale(identifier: "ar_EG")).toString(NSNumber(value: 5)) == "٠٥")
    }

    @Test("rejects invalid pattern", arguments: [
        ##"{"pattern":""}"##,
        ##"{"pattern":"¤#,##0.00"}"##,
        ##"{"pattern":"0;(0);x"}"##,
        ##"{"pattern":"0';';(0)"}"##,
        ##"{"pattern":"#,##0","rounding":"unnecessary"}"##,
    ])
    func invalid(json: String) {
        #expect(throws: DecodingError.self) { try decode(Schema.NumberConverter.self, json) }
    }
}
