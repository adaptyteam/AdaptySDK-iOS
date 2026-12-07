//
//  VC.DateTimeConverter.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 24.02.2026.
//

import Foundation

extension VC {
    struct DateTimeConverter: AdaptyUITagValueConverter {
        let formatter: DateFormatter

        func toString(_ value: Any) -> String? {
            switch value {
            case let value as Date:
                formatter.string(from: value)
            case is Bool:
                nil
            case let value as NSNumber:
                formatter.string(from: Date(timeIntervalSince1970: value.doubleValue / 1000.0))
            default:
                nil
            }
        }

        func withLocale(_ locale: Locale) -> Self {
            // a copy: one schema can build configurations for several locales
            guard let formatter = formatter.copy() as? DateFormatter else { return self }
            formatter.locale = locale
            return .init(formatter: formatter)
        }
    }
}

extension DateFormatter.Style {
    init?(fromString: String) {
        switch fromString {
        case "none":
            self = .none
        case "full":
            self = .full
        case "long":
            self = .long
        case "medium":
            self = .medium
        case "short":
            self = .short
        default:
            return nil
        }
    }

    var stringValue: String {
        switch self {
        case .none:
            "none"
        case .full:
            "full"
        case .long:
            "long"
        case .medium:
            "medium"
        case .short:
            "short"
        @unknown default:
            "none"
        }
    }
}
