//
//  Schema.Screen.LayoutBehaviour.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 18.02.2026.
//

extension Schema.Screen {
    typealias LayoutBehaviour = VC.Screen.LayoutBehaviour
}

extension Schema.Screen.LayoutBehaviour: RawRepresentable {
    private enum Key {
        static let splitPanes = "split_panes"
        static let overlaidPanes = "overlaid_panes"
    }

    init?(rawValue value: String) {
        switch value {
        case Key.splitPanes: self = .splitPanes
        case Key.overlaidPanes: self = .overlaidPanes
        default: return nil
        }
    }

    var rawValue: String {
        switch self {
        case .splitPanes: Key.splitPanes
        case .overlaidPanes: Key.overlaidPanes
        }
    }
}

extension Schema.Screen.LayoutBehaviour: Codable {}
