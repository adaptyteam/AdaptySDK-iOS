//
//  VirtualCurrencyTag.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 07.12.2026.
//

import Foundation

/// Rich text tag with a virtual currency balance value:
/// `VC_<CURRENCY_ID>[:<FIELD>]`, e.g. `VC_COINS` or `VC_COINS:AVAILABLE`.
/// The field defaults to `AVAILABLE`.
///
/// The `VC_` prefix is reserved by the SDK: every tag with it is resolved here and never
/// reaches the app's tag resolver. A tag with an unknown field or an empty currency id
/// is still a virtual currency tag; it just never resolves, so the string's fallback is shown.
///
/// With a field, the currency id is everything between the prefix and the last `:`.
struct VirtualCurrencyTag: Equatable {
    enum Field: String {
        case available = "AVAILABLE"
    }

    static let prefix = "VC_"

    let currency: String
    /// `nil` for a field this SDK does not know.
    let field: Field?

    init?(_ tag: String) {
        guard tag.hasPrefix(Self.prefix) else { return nil }

        let body = tag.dropFirst(Self.prefix.count)
        if let separator = body.lastIndex(of: ":") {
            currency = String(body[..<separator])
            field = Field(rawValue: String(body[body.index(after: separator)...]))
        } else {
            currency = String(body)
            field = .available
        }
    }
}
