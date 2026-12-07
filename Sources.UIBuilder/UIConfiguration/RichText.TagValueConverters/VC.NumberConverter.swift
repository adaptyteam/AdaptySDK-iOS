//
//  VC.NumberConverter.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 21.04.2026.
//

import Foundation

extension VC {
    enum NumberConverter: AdaptyUITagValueConverter {
        case printf(String, decimalSeparator: String?)
        case formatter(NumberFormatter)

        static func printf(_ format: String) -> Self {
            .printf(format, decimalSeparator: Locale.current.decimalSeparator)
        }

        func toString(_ value: Any) -> String? {
            switch self {
            case let .formatter(formatter):
                switch value {
                case let value as UInt:
                    formatter.string(from: NSDecimalNumber(value: value))
                case let value as Int:
                    formatter.string(from: NSDecimalNumber(value: value))
                case let value as NSNumber:
                    formatter.string(from: value)
                default: nil
                }
            case let .printf(format, separator):
                switch value {
                case let value as UInt:
                    Self.toString(number: value, format: format, decimalSeparator: separator)
                case let value as Int:
                    Self.toString(number: value, format: format, decimalSeparator: separator)
                case let value as Double:
                    Self.toString(number: value, format: format, decimalSeparator: separator)
                case let value as NSNumber:
                    Self.toString(number: value, format: format, decimalSeparator: separator)
                default:
                    nil
                }
            }
        }

        func withLocale(_ newLocale: Locale) -> Self {
            switch self {
            case let .printf(format, separator):
                guard separator != newLocale.decimalSeparator else { return self }
                return .printf(format, decimalSeparator: newLocale.decimalSeparator)
            case let .formatter(formatter):
                guard let formatter = formatter.copy() as? NumberFormatter else { return self }
                formatter.locale = newLocale
                return .formatter(formatter)
            }
        }
    }
}

extension VC.NumberConverter {
    @inlinable
    func toString(integer value: Int) -> String {
        switch self {
        case let .formatter(formatter):
            formatter.string(from: NSDecimalNumber(value: value)) ?? String(value)
        case let .printf(format, separator):
            Self.toString(number: value, format: format, decimalSeparator: separator)
        }
    }

    @inlinable
    static func toString(number: NSNumber, format: String, decimalSeparator: String?) -> String {
        if format.hasSuffix("d") {
            String(format: format, number.intValue)
        } else {
            String(format: format, number.doubleValue, decimalSeparator: decimalSeparator)
        }
    }

    @inlinable
    static func toString(number: UInt, format: String, decimalSeparator: String?) -> String {
        if format.hasSuffix("d") {
            String(format: format, number)
        } else {
            String(format: format, Double(number), decimalSeparator: decimalSeparator)
        }
    }

    @inlinable
    static func toString(number: Int, format: String, decimalSeparator: String?) -> String {
        if format.hasSuffix("d") {
            String(format: format, number)
        } else {
            String(format: format, Double(number), decimalSeparator: decimalSeparator)
        }
    }

    @inlinable
    static func toString(number: Double, format: String, decimalSeparator: String?) -> String {
        if format.hasSuffix("d") {
            guard !number.isNaN else { return "nan" }

            if let integer = Int(exactly: number.rounded(.towardZero)) {
                return String(format: format, integer)
            } else if number.sign == .minus {
                return String(format: format, Int.min)
            } else {
                return String(format: format, Int.max)
            }
        } else {
            return String(format: format, number, decimalSeparator: decimalSeparator)
        }
    }
}

extension String {
    init(format: String, _ double: Double, decimalSeparator separator: String?) {
        if let separator, separator != "." {
            self = String(format: format, double).replacingOccurrences(of: ".", with: separator)
        } else {
            self.init(format: format, double)
        }
    }
}
