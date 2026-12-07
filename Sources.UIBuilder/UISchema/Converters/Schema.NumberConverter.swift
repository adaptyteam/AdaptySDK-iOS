//
//  Schema.NumberConverter.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 21.04.2026.
//

import Foundation

extension Schema {
    typealias NumberConverter = VC.NumberConverter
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

        guard !pattern.isEmpty, !pattern.contains("¤") else {
            throw DecodingError.dataCorruptedError(forKey: .pattern, in: container, debugDescription: "wrong pattern: \(pattern)")
        }

        let formatter = NumberFormatter()
        formatter.positiveFormat = pattern

        if let name = try container.decodeIfPresent(String.self, forKey: .rounding) {
            switch name {
            case "half_even": formatter.roundingMode = .halfEven
            case "half_up": formatter.roundingMode = .halfUp
            case "half_down": formatter.roundingMode = .halfDown
            case "up": formatter.roundingMode = .up
            case "down": formatter.roundingMode = .down
            case "ceiling": formatter.roundingMode = .ceiling
            case "floor": formatter.roundingMode = .floor
            default: throw DecodingError.dataCorruptedError(forKey: .rounding, in: container, debugDescription: "wrong rounding: \(name)")
            }
        }

        return .formatter(formatter)
    }
}
