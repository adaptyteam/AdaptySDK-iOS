//
//  VirtualCurrencyTag.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 07.12.2026.
//

import Foundation

/// Rich text tag with a virtual currency balance value:
/// `ADAPTY_VC_<CURRENCY_ID>:<FIELD>`, e.g. `ADAPTY_VC_COINS:AVAILABLE`.
///
/// The currency id is everything between the prefix and the last `:`,
/// so it may contain `_` and `:`.
struct VirtualCurrencyTag: Equatable {
    enum Field: String {
        case available = "AVAILABLE"
    }

    static let prefix = "ADAPTY_VC_"

    let currency: String
    let field: Field

    init?(_ tag: String) {
        guard tag.hasPrefix(Self.prefix),
              let separator = tag.lastIndex(of: ":"),
              let field = Field(rawValue: String(tag[tag.index(after: separator)...]))
        else { return nil }

        let currency = tag[tag.index(tag.startIndex, offsetBy: Self.prefix.count) ..< separator]
        guard !currency.isEmpty else { return nil }

        self.currency = String(currency)
        self.field = field
    }

    var value: UInt {
        // shortcut: 100500 for every currency and field, read the profile balances once AdaptyUI passes them in
        100_500
    }
}
