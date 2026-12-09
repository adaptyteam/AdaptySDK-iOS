//
//  Schema.Screen.ScrollBehaviour.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 09.12.2026.
//


extension Schema.Screen {
    typealias ScrollBehaviour = VC.Screen.ScrollBehaviour
}

extension Schema.Screen.ScrollBehaviour: RawRepresentable {
    private enum Key {
        static let never = "never"
        static let auto = "auto"
        static let always = "always"
    }

    init?(rawValue value: String) {
        switch value {
        case Key.never: self = .never
        case Key.auto: self = .auto
        case Key.always: self = .always
        default: return nil
        }
    }

    var rawValue: String {
        switch self {
        case .never: Key.never
        case .auto: Key.auto
        case .always: Key.always
        }
    }
}

extension Schema.Screen.ScrollBehaviour: Codable {}
