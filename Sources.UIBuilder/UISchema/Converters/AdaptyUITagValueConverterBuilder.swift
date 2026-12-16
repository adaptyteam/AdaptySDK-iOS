//
//  AdaptyUITagValueConverterBuilder.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 09.12.2026.
//

import Foundation

protocol AdaptyUITagValueConverterBuilder: Sendable {
    associatedtype Converter: AdaptyUITagValueConverter

    func applyLocale(_ locale: Locale) -> Converter
}
