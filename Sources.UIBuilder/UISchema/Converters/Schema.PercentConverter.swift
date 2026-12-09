//
//  Schema.PercentConverter.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 20.04.2026.
//

import Foundation

extension Schema {
    struct PercentConverter {
        let converter: Schema.NumberConverter
    }
}

extension Schema.PercentConverter: AdaptyUITagValueConverterBuilder {
    func applyLocale(_ locale: Locale) -> VC.PercentConverter {
        VC.PercentConverter(converter: converter.applyLocale(locale))
    }
}

extension Schema.PercentConverter: Decodable {
    init(from decoder: any Decoder) throws {
        converter = try Schema.NumberConverter(from: decoder)
    }
}
