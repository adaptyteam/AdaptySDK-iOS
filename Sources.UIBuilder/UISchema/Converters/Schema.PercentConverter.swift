//
//  Schema.PercentConverter.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 20.04.2026.
//

import Foundation

extension Schema {
    typealias PercentConverter = VC.PercentConverter
}

extension Schema.PercentConverter: Decodable {
    init(from decoder: any Decoder) throws {
        converter = try Schema.NumberConverter(from: decoder)
    }
}
