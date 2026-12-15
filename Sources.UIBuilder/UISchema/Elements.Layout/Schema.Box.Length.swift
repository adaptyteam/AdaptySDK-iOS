//
//  Schema.Box.Length.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 26.11.2025.
//

import Foundation

extension Schema.Box {
    typealias Length = VC.Box.Length
}

extension Schema.Box.Length: Decodable {
    enum CodingKeys: String, CodingKey {
        case sizing
        case min
        case max
        case legacyShrink = "shrink"
        case legacyFillMax = "fill_max"
    }

    init(from decoder: Decoder) throws {
        if let value = try? decoder.singleValueContainer().decode(Schema.Unit.self) {
            self = .fixed(value)
            return
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        let min = try container.decodeIfPresent(Schema.Unit.self, forKey: .min)
        let max = try container.decodeIfPresent(Schema.Unit.self, forKey: .max)

        if container.contains(.sizing) {
            switch try container.decodeIfPresent(String.self, forKey: .sizing) {
            case "fill": self = .fill(min: min, max: max)
            case "hug", nil: self = .hug(min: min, max: max)
            default: self = .unknown(min: min, max: max)
            }
        } else if try container.decodeIfPresent(Bool.self, forKey: .legacyFillMax) == true {
            self = .fill(min: min, max: max)
        } else {
            let lower = try min ?? container.decodeIfPresent(Schema.Unit.self, forKey: .legacyShrink)
            guard lower != nil || max != nil else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Missing box length"))
            }
            self = .hug(min: lower, max: max)
        }
    }
}
