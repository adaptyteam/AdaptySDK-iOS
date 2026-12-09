//
//  VC.Screen.LayoutBehaviour.swift
//  Adapty
//
//  Created by Aleksei Valiano on 18.02.2026.
//

import Foundation

extension VC.Screen {
    enum LayoutBehaviour: Sendable {
        @available(*, deprecated, renamed: "overlaidPanes")
        case `default`
        @available(*, deprecated, renamed: "overlaidPanes")
        case flat
        @available(*, deprecated, renamed: "overlaidPanes")
        case transparent
        @available(*, deprecated, renamed: "splitPanes")
        case hero

        case splitPanes
        case overlaidPanes
    }
}
