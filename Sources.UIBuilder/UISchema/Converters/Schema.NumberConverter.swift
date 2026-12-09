//
//  Schema.NumberConverter.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 21.04.2026.
//

import Foundation

extension Schema {
    enum NumberConverter {
        case printf(String)
        case formatter(pattern: String, rounding: NumberFormatter.RoundingMode)
    }
}

extension Schema.NumberConverter: AdaptyUITagValueConverterBuilder {
    func applyLocale(_ locale: Locale) -> VC.NumberConverter {
        switch self {
        case let .printf(format):
            return VC.NumberConverter.printf(format, decimalSeparator: locale.decimalSeparator)
        case let .formatter(pattern, rounding):
            let parts = pattern.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
            let formatter = NumberFormatter()
            formatter.locale = locale
            formatter.positiveFormat = String(parts[0])
            // set apart: with `;` inside positiveFormat iOS drops the `%` / `‰` multiplier
            if parts.count == 2, !parts[1].isEmpty {
                formatter.negativeFormat = String(parts[1])
            }
            formatter.roundingMode = rounding

            return VC.NumberConverter.formatter(formatter)
        }
    }
}

extension Schema.NumberConverter: Decodable {
    private enum CodingKeys: String, CodingKey {
        case format
        case pattern
        case rounding
    }

    init(from decoder: any Decoder) throws {
        self = try Self.decode(from: decoder, integerOnly: false) ?? .printf("%ld")
    }

    static func decode(from decoder: any Decoder, integerOnly: Bool) throws -> Self? {
        if let pattern = try decodePattern(from: decoder) {
            pattern
        } else if let format = try Self.decodeFormat(from: decoder, integerOnly: integerOnly) {
            format
        } else {
            nil
        }
    }

    static func decodeFormat(from decoder: any Decoder, integerOnly: Bool) throws -> Self? {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        guard var value = try container.decodeIfPresent(String.self, forKeys: .format) else { return nil }

        let regx = integerOnly ? #"^%[+\-0 ]*(\d+)?(\.\d+)?d$"# : #"^%[+\-0 ]*(\d+)?(\.\d+)?[df]$"#
        guard value.range(of: regx, options: .regularExpression) != nil else {
            throw DecodingError.dataCorruptedError(forKey: .format, in: container, debugDescription: "wrong format: \(value)")
        }

        if value.hasSuffix("d"), !value.hasSuffix("ld") {
            value = value.dropLast() + "ld"
        }

        return .printf(value)
    }

    static func decodePattern(from decoder: any Decoder) throws -> Self? {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        guard let pattern = try container.decodeIfPresent(String.self, forKey: .pattern) else { return nil }

        let parts = pattern.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
        guard !pattern.isEmpty, !pattern.contains("¤"), parts.count == 1 || !parts[1].contains(";") else {
            throw DecodingError.dataCorruptedError(forKey: .pattern, in: container, debugDescription: "wrong pattern: \(pattern)")
        }

        var roundingMode: NumberFormatter.RoundingMode = .halfEven

        if let name = try container.decodeIfPresent(String.self, forKey: .rounding) {
            switch name {
            case "half_even": roundingMode = .halfEven
            case "half_up": roundingMode = .halfUp
            case "half_down": roundingMode = .halfDown
            case "up": roundingMode = .up
            case "down": roundingMode = .down
            case "ceiling": roundingMode = .ceiling
            case "floor": roundingMode = .floor
            default: throw DecodingError.dataCorruptedError(forKey: .rounding, in: container, debugDescription: "wrong rounding: \(name)")
            }
        }

        return .formatter(pattern: pattern, rounding: roundingMode)
    }
}
