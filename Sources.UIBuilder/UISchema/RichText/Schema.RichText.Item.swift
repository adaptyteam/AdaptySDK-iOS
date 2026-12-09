//
//  Schema.RichText.Item.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 09.01.2026.
//

import Foundation

extension Schema.RichText {
    struct Item {
        let converter: (any AdaptyUITagValueConverterBuilder)?
        let value: VC.RichText.Item

        init(_ value: VC.RichText.Item, converter: (any AdaptyUITagValueConverterBuilder)? = nil) {
            self.converter = converter
            self.value = value
        }
    }
}

extension Schema.RichText.Item {
    func applyLocale(_ locale: Locale) -> VC.RichText.Item {
        guard case let .tag(value, attributes, _, action) = value, let converter else { return value }
        return .tag(value, attributes, converter.applyLocale(locale), action)
    }
}

extension Schema.RichText.Item: Decodable {
    enum CodingKeys: String, CodingKey {
        case text
        case tag
        case image
        case attributes
        case action
        case converter
        case format
    }

    init(from decoder: Decoder) throws {
        if let value = try? (try? decoder.singleValueContainer())?.decode(String.self) {
            self.init(.text(value, nil, nil))
            return
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)

        if container.contains(.text) {
            try self.init(.text(
                container.decode(String.self, forKey: .text),
                container.decodeIfPresent(Schema.RichText.Attributes.self, forKey: .attributes),
                container.decodeIfPresent(Schema.Action.self, forKey: .action)
            ))
        } else if container.contains(.tag) {
            var tag = try container.decode(String.self, forKey: .tag)

            let converter: (any AdaptyUITagValueConverterBuilder)?

            if container.exist(.converter) {
                converter = try Schema.Converter.tagValueConverter(from: decoder)
            } else if tag == "PERCENT", container.exist(.format) {
                converter = try? Schema.PercentConverter(from: decoder)
            } else if tag.hasPrefix("TIMER_") {
                converter = Self.legacyConverterFromTimer(tag: tag)
                if converter != nil {
                    tag = "TIMER"
                }
            } else {
                converter = nil
            }

            try self.init(.tag(
                tag,
                container.decodeIfPresent(Schema.RichText.Attributes.self, forKey: .attributes),
                nil,
                container.decodeIfPresent(Schema.Action.self, forKey: .action)
            ), converter: converter)
        } else if container.contains(.image) {
            try self.init(.image(
                container.decode(Schema.AssetReference.self, forKey: .image),
                container.decodeIfPresent(Schema.RichText.Attributes.self, forKey: .attributes)
            ))
        } else {
            self.init(.unknown)
        }
    }
}

extension Schema.RichText.Item {
    static func legacyConverterFromTimer(tag value: String) -> Schema.TimerConverter? {
        return switch value {
        case "TIMER_h": .init(converter: .printf("%.1ld"), style: .hours)
        case "TIMER_hh": .init(converter: .printf("%.2ld"), style: .hours)
        case "TIMER_m": .init(converter: .printf("%.1ld"), style: .minutes)
        case "TIMER_mm": .init(converter: .printf("%.2ld"), style: .minutes)
        case "TIMER_s": .init(converter: .printf("%.1ld"), style: .seconds)
        case "TIMER_ss": .init(converter: .printf("%.2ld"), style: .seconds)
        case "TIMER_S": .init(converter: .printf("%ld"), style: .deciseconds)
        case "TIMER_SS": .init(converter: .printf("%02ld"), style: .centiseconds)
        case "TIMER_SSS": .init(converter: .printf("%03ld"), style: .milliseconds)
        default:
            totalToConverter(tag: value, prefix: "TIMER_Total_Days_", style: .totalDays)
                ?? totalToConverter(tag: value, prefix: "TIMER_Total_Hours_", style: .totalHours)
                ?? totalToConverter(tag: value, prefix: "TIMER_Total_Minutes_", style: .totalMinutes)
                ?? totalToConverter(tag: value, prefix: "TIMER_Total_Seconds_", style: .totalSeconds)
                ?? totalToConverter(tag: value, prefix: "TIMER_Total_Milliseconds_", style: .totalMilliseconds)
        }

        func totalToConverter(
            tag value: String,
            prefix: String,
            style: Schema.TimerConverter.Style
        ) -> Schema.TimerConverter? {
            guard value.hasPrefix(prefix) else { return nil }

            let precision = Int(value.dropFirst(prefix.count)) ?? 0
            return .init(converter: .printf("%.\(precision)ld"), style: style)
        }
    }
}
