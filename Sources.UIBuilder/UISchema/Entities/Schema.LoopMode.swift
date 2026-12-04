//
//  Schema.LoopMode.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 25.11.2025.
//

import Foundation

extension Schema {
    typealias LoopMode = VC.LoopMode
}

extension Schema.LoopMode: RawRepresentable {
    private enum Key {
        static let normal = "normal"
        static let pingPong = "ping_pong"
    }

    init?(rawValue value: String) {
        switch value {
        case Key.normal: self = .normal
        case Key.pingPong: self = .pingPong
        default: return nil
        }
    }

    var rawValue: String {
        switch self {
        case .normal: Key.normal
        case .pingPong: Key.pingPong
        }
    }
}

extension Schema.LoopMode: Codable {}
