//
//  TimerConverterBoundsTests.swift
//  AdaptyTests
//

@testable import AdaptyUIBuilder
import Foundation
import Testing

/// Timer values come from JS too, so NaN, infinity and huge numbers must not trap in `Int(_:)`.
@Suite("Timer converter bounds")
struct TimerConverterBoundsTests {
    private func decode(_ json: String) throws -> Schema.TimerConverter {
        try JSONDecoder().decode(Schema.TimerConverter.self, from: Data(json.utf8))
    }

    @Test("Out of range values are clamped", arguments: [
        (Double.nan, "0"),
        (-Double.infinity, "0"),
        (-5, "0"),
        (Double.infinity, "1000000000000000000"),
        (1e300, "1000000000000000000"),
    ])
    func clamped(value: Double, expected: String) throws {
        let converter = try decode(#"{"converter":"total_milliseconds"}"#)
        #expect(converter.applyLocale(Locale(identifier: "en_US")).toString(NSNumber(value: value)) == expected)
    }

    @Test("Every timer converter survives infinity", arguments: [
        "days",
        "hours",
        "minutes",
        "seconds",
        "deciseconds",
        "centiseconds",
        "milliseconds",
        "total_days",
        "total_hours",
        "total_minutes",
        "total_seconds",
        "total_milliseconds",
    ])
    func infinity(name: String) throws {
        let converter = try decode(#"{"converter":"\#(name)"}"#)
        #expect(converter.applyLocale(Locale(identifier: "en_US")).toString(NSNumber(value: Double.infinity)) != nil)
    }
}

/// A known timer name with a broken config fails decoding; an unknown converter name stays `nil`.
@Suite("Tag value converter decoding")
struct TagValueConverterDecodingTests {
    private struct Probe: Decodable {
        let converter: (any AdaptyUITagValueConverterBuilder)?
        init(from decoder: any Decoder) throws {
            converter = try Schema.Converter.tagValueConverter(from: decoder)
        }
    }

    private func decode(_ json: String) throws -> (any AdaptyUITagValueConverterBuilder)? {
        try JSONDecoder().decode(Probe.self, from: Data(json.utf8)).converter
    }

    @Test("Every timer name decodes", arguments: [
        "days",
        "hours",
        "minutes",
        "seconds",
        "deciseconds",
        "centiseconds",
        "milliseconds",
        "total_days",
        "total_hours",
        "total_minutes",
        "total_seconds",
        "total_milliseconds",
    ])
    func timerName(name: String) throws {
        #expect(try decode(#"{"converter":"\#(name)"}"#) is Schema.TimerConverter)
    }

    @Test("Broken timer config throws", arguments: [
        #"{"converter":"seconds","format":"%.2f"}"#,
        #"{"converter":"seconds","pattern":""}"#,
        #"{"converter":"centiseconds","pattern":"¤0"}"#,
        #"{"converter":"total_seconds","pattern":"0","rounding":"unnecessary"}"#,
    ])
    func brokenTimer(json: String) {
        #expect(throws: DecodingError.self) { try decode(json) }
    }

    @Test("Unknown converter is nil")
    func unknown() throws {
        #expect(try decode(#"{"converter":"from_the_future","pattern":""}"#) == nil)
    }
}
