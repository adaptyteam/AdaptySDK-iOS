//
//  AdaptyPriceStyle.swift
//  AdaptySDK
//
//  Created by Alexey Goncharov on 03.11.2026.
//

import Foundation

/// The way the App Store writes prices in a storefront, read off a product's `displayPrice`.
///
/// `displayPrice` is formatted by Apple, and no `Locale` reproduces it everywhere
/// (`31,99 zł` while `priceFormatStyle` writes `31,99 PLN`). Amounts the SDK derives from the price
/// are written with the same currency text, separators, fraction digits and digits as `displayPrice`.
///
/// The style is `nil` when `price` written by it is not exactly `displayPrice`
/// (`Rp 19ribu`, Indian grouping); callers fall back to `priceFormatStyle` then.
///
/// Not a `FormatStyle`: it is read off one string and only writes amounts of that currency.
package struct AdaptyPriceStyle: Sendable, Equatable {
    let prefix: String
    let suffix: String
    let decimalSeparator: String
    let groupingSeparator: String?
    /// `nil` when `displayPrice` has no fraction (`₹ 40`): whole amounts are written without one,
    /// the rest with the currency's fraction digits.
    let fractionDigits: Int?
    let currencyFractionDigits: Int
    let zero: Unicode.Scalar

    package init?(displayPrice: String, price: Decimal, style: Decimal.FormatStyle.Currency) {
        let chars = Array(displayPrice)
        guard let first = chars.firstIndex(where: \.isPriceDigit),
              let last = chars.lastIndex(where: \.isPriceDigit),
              let zero = chars[first].digitZero
        else { return nil }

        // The number: digit groups split by single separators.
        var groups = [""]
        var separators = [Character]()
        for char in chars[first ... last] {
            if char.isPriceDigit {
                // Digits of two numbering systems are not one number.
                guard char.digitZero == zero else { return nil }
                groups[groups.count - 1].append(char)
            } else if groups.last!.isEmpty || !char.isPriceSeparator {
                return nil
            } else {
                separators.append(char)
                groups.append("")
            }
        }

        let currencyFractionDigits = style.currencyFractionDigits
        let localeDecimalSeparator = style.locale.decimalSeparator ?? "."

        // The last separator is decimal or grouping; the price decides which one.
        let readings: [(decimal: Character?, grouping: [Character])] =
            if let lastSeparator = separators.last { [(lastSeparator, Array(separators.dropLast())), (nil, separators)] } else { [(nil, [])] }

        for reading in readings {
            let integerGroups = reading.decimal == nil ? groups : Array(groups.dropLast())
            let fraction = reading.decimal == nil ? nil : groups.last
            guard Set(reading.grouping).count <= 1,
                  integerGroups.dropFirst().allSatisfy({ $0.count == 3 }),
                  integerGroups.first!.count <= (integerGroups.count > 1 ? 3 : .max),
                  let value = Decimal(string: (integerGroups.joined() + (fraction.map { "." + $0 } ?? "")).asciiDigits(zero: zero), locale: Locale(identifier: "en_US_POSIX")),
                  value == price
            else { continue }

            let groupingSeparator = reading.grouping.first.map(String.init)
            let decimalSeparator = reading.decimal.map(String.init)
                ?? (localeDecimalSeparator == groupingSeparator ? Self.counterpart[localeDecimalSeparator] ?? "." : localeDecimalSeparator)
            let candidate = AdaptyPriceStyle(
                prefix: String(chars[..<first]),
                suffix: String(chars[(last + 1)...]),
                decimalSeparator: decimalSeparator,
                // The App Store groups with the other of `.` and `,` when the price is too small to show it.
                groupingSeparator: groupingSeparator ?? Self.counterpart[decimalSeparator],
                fractionDigits: fraction?.count,
                currencyFractionDigits: currencyFractionDigits,
                zero: zero
            )
            guard candidate.format(price) == displayPrice else { return nil }
            self = candidate
            return
        }
        return nil
    }

    private init(prefix: String, suffix: String, decimalSeparator: String, groupingSeparator: String?, fractionDigits: Int?, currencyFractionDigits: Int, zero: Unicode.Scalar) {
        self.prefix = prefix
        self.suffix = suffix
        self.decimalSeparator = decimalSeparator
        self.groupingSeparator = groupingSeparator
        self.fractionDigits = fractionDigits
        self.currencyFractionDigits = currencyFractionDigits
        self.zero = zero
    }

    private static let counterpart = [".": ",", ",": ".", "\u{066B}": "\u{066C}", "\u{066C}": "\u{066B}"]

    /// A price per period: `value` written like `displayPrice` and rounded up, so it is never below the real one.
    /// Written with `style` when `displayPrice` cannot be reproduced.
    package static func formatRoundedUp(_ value: Decimal, displayPrice: String, price: Decimal, style: Decimal.FormatStyle.Currency) -> String {
        AdaptyPriceStyle(displayPrice: displayPrice, price: price, style: style)?.format(value, rounding: .up)
            ?? style.rounded(rule: .up).format(value)
    }

    /// `rounding` applies at the fraction digits the amount is written with.
    package func format(_ value: Decimal, rounding: NSDecimalNumber.RoundingMode = .bankers) -> String {
        prefix + amountParts(value, rounding: rounding).amount + suffix
    }

    /// The number without the currency: the whole amount, its integer part with grouping, and the fraction digits.
    package func amountParts(_ value: Decimal, rounding: NSDecimalNumber.RoundingMode = .bankers) -> (amount: String, integer: String, fraction: String?) {
        let digits = fractionDigits ?? (value.rounded(currencyFractionDigits, rounding).isWhole ? 0 : currencyFractionDigits)
        // ponytail: negative amounts are not prices, the sign is dropped.
        let scaled = "\((abs(value).rounded(digits, rounding) * pow(Decimal(10), digits)).rounded(0))"
        let padded = String(repeating: "0", count: max(0, digits + 1 - scaled.count)) + scaled

        var integer = String(padded.dropLast(digits))
        // ponytail: groups of three only, lakh grouping (`1,23,456`) falls back.
        if let groupingSeparator {
            var index = integer.endIndex
            while integer.distance(from: integer.startIndex, to: index) > 3 {
                index = integer.index(index, offsetBy: -3)
                integer.insert(contentsOf: groupingSeparator, at: index)
            }
        }
        integer = integer.digits(zero: zero)
        let fraction = digits > 0 ? String(padded.suffix(digits)).digits(zero: zero) : nil
        return (integer + (fraction.map { decimalSeparator + $0 } ?? ""), integer, fraction)
    }
}

private extension Character {
    /// The zero of the numbering system of a decimal digit: `0` for `7`, `٠` for `٧`.
    var digitZero: Unicode.Scalar? {
        guard unicodeScalars.count == 1, let scalar = unicodeScalars.first,
              scalar.properties.numericType == .decimal, let value = wholeNumberValue
        else { return nil }
        return Unicode.Scalar(scalar.value - UInt32(value))
    }

    var isPriceDigit: Bool { digitZero != nil }
    var isPriceSeparator: Bool { [".", ",", "'", "\u{2019}", "\u{066B}", "\u{066C}"].contains(self) || isWhitespace }
}

private extension String {
    func digits(zero: Unicode.Scalar) -> String {
        guard zero != "0" else { return self }
        return String(String.UnicodeScalarView(unicodeScalars.map { $0.properties.numericType == .decimal ? Unicode.Scalar(zero.value + $0.value - 48)! : $0 }))
    }

    func asciiDigits(zero: Unicode.Scalar) -> String {
        guard zero != "0" else { return self }
        return String(String.UnicodeScalarView(unicodeScalars.map { $0.properties.numericType == .decimal ? Unicode.Scalar($0.value - zero.value + 48)! : $0 }))
    }
}

private extension Decimal {
    func rounded(_ scale: Int, _ mode: NSDecimalNumber.RoundingMode = .bankers) -> Decimal {
        var value = self, result = Decimal()
        NSDecimalRound(&result, &value, scale, mode)
        return result
    }

    var isWhole: Bool { self == rounded(0) }
}

private extension Decimal.FormatStyle.Currency {
    var currencyFractionDigits: Int {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = locale
        formatter.currencyCode = currencyCode
        return formatter.maximumFractionDigits
    }
}
