//
//  VC.PercentConverter.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 20.04.2026.
//

import Foundation

extension VC {
    struct PercentConverter: AdaptyUITagValueConverter {
        let converter: VC.NumberConverter

        func toString(_ value: Any) -> String? {
            switch value {
            case let value as Double:
                toString(percent: value)
            case let value as NSNumber:
                toString(percent: value.doubleValue)
            default:
                nil
            }
        }

        func withLocale(_ locale: Locale) -> Self {
            .init(converter: converter.withLocale(locale))
        }
    }
}

extension VC.PercentConverter {
    @inlinable
    func toString(percent: Double) -> String? {
        let fraction = min(1, max(0, percent))

        switch converter {
        case let .formatter(formatter):
            return formatter.string(from: NSNumber(value: fraction))
        case let .printf(format, separator):
            let percent = fraction * 100
            return if format.hasSuffix("d") {
                String(format: format, Int(percent))
            } else {
                String(format: format, percent, decimalSeparator: separator)
            }
        }
    }
}
