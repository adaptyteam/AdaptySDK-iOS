//
//  Schema.DateTimeConverter.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 13.04.2026.
//

import Foundation

extension Schema {
    enum DateTimeConverter {
        case dateFormat(String)
        case style(date: DateFormatter.Style, time: DateFormatter.Style)
    }
}

extension Schema.DateTimeConverter: AdaptyUITagValueConverterBuilder {
    func applyLocale(_ locale: Locale) -> VC.DateTimeConverter {
        let formatter = DateFormatter()
        formatter.locale = locale
        switch self {
        case let .dateFormat(value):
            formatter.dateFormat = value
        case let .style(date, time):
            formatter.dateStyle = date
            formatter.timeStyle = time
        }
        return VC.DateTimeConverter(formatter: formatter)
    }
}

extension Schema.DateTimeConverter: Decodable {
    private enum CodingKeys: String, CodingKey {
        case format
        case date = "date_style"
        case time = "time_style"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        if let value = try container.decodeIfPresent(String.self, forKeys: .format) {
            self = .dateFormat(value)
        } else {
            self = try .style(
                date: container.decodeIfPresent(String.self, forKeys: .date).flatMap(DateFormatter.Style.init) ?? .none,
                time: container.decodeIfPresent(String.self, forKeys: .time).flatMap(DateFormatter.Style.init) ?? .none
            )
        }
    }
}
