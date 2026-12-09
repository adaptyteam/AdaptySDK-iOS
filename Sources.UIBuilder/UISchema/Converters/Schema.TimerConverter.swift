//
//  Schema.TimerConverter.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 20.04.2026.
//

import Foundation

extension Schema {
    struct TimerConverter {
        typealias Style = VC.TimerConverter.Style

        let converter: Schema.NumberConverter
        let style: Style
    }
}

extension Schema.TimerConverter: AdaptyUITagValueConverterBuilder {
    func applyLocale(_ locale: Locale) -> VC.TimerConverter {
        VC.TimerConverter(converter: converter.applyLocale(locale), style: style)
    }
}

extension Schema.TimerConverter: Decodable {
    private enum CodingKeys: String, CodingKey {
        case converter
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let name = try container.decode(String.self, forKeys: .converter)

        guard let converter = try Self.decodeIfPresent(from: decoder, name: name) else {
            throw DecodingError.dataCorruptedError(forKey: .converter, in: container, debugDescription: "Unknown converter \(name)")
        }

        self = converter
    }

    static func decodeIfPresent(from decoder: any Decoder) throws -> Self? {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let name = try container.decode(String.self, forKeys: .converter)
        return try decodeIfPresent(from: decoder, name: name)
    }

    private static func decodeIfPresent(
        from decoder: any Decoder,
        name: String
    ) throws -> Self? {
        switch name {
        case "days":
            try .init(converter: Schema.NumberConverter.decode(from: decoder, integerOnly: true) ?? .printf("%01ld"), style: .days)
        case "hours":
            try .init(converter: Schema.NumberConverter.decode(from: decoder, integerOnly: true) ?? .printf("%01ld"), style: .hours)
        case "minutes":
            try .init(converter: Schema.NumberConverter.decode(from: decoder, integerOnly: true) ?? .printf("%01ld"), style: .minutes)
        case "seconds":
            try .init(converter: Schema.NumberConverter.decode(from: decoder, integerOnly: true) ?? .printf("%01ld"), style: .seconds)
        case "deciseconds":
            try .init(converter: Schema.NumberConverter.decodePattern(from: decoder) ?? .printf("%ld"), style: .deciseconds)
        case "centiseconds":
            try .init(converter: Schema.NumberConverter.decodePattern(from: decoder) ?? .printf("%02ld"), style: .centiseconds)
        case "milliseconds":
            try .init(converter: Schema.NumberConverter.decodePattern(from: decoder) ?? .printf("%03ld"), style: .milliseconds)
        case "total_days":
            try .init(converter: Schema.NumberConverter.decode(from: decoder, integerOnly: true) ?? .printf("%ld"), style: .totalDays)
        case "total_hours":
            try .init(converter: Schema.NumberConverter.decode(from: decoder, integerOnly: true) ?? .printf("%ld"), style: .totalHours)
        case "total_minutes":
            try .init(converter: Schema.NumberConverter.decode(from: decoder, integerOnly: true) ?? .printf("%ld"), style: .totalMinutes)
        case "total_seconds":
            try .init(converter: Schema.NumberConverter.decode(from: decoder, integerOnly: true) ?? .printf("%ld"), style: .totalSeconds)
        case "total_milliseconds":
            try .init(converter: Schema.NumberConverter.decode(from: decoder, integerOnly: true) ?? .printf("%ld"), style: .totalMilliseconds)
        default:
            nil
        }
    }
}
