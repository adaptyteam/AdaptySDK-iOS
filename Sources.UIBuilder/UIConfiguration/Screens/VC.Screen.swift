//
//  VC.Screen.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 28.03.2024
//

import Foundation

extension VC {
    struct Screen: Sendable {
        let id: String
        let poolElements: [VC.Element]
        let background: [AlignedElement]?
        let overlay: [AlignedElement]?
        let screenActions: ScreenActions

        let mainPane: Pane?
        let footerPane: Pane?
        let layoutBehaviour: LayoutBehaviour 
        let footerMaxHeight: VC.Unit
        let mainScrollValue: Variable?
        let footerScrollValue: Variable?
    }
}

extension VC.Screen {

    @available(*, deprecated, renamed: "coverPane")
    var cover: VC.Box? { nil }
    @available(*, deprecated, renamed: "contentPane")
    var content: VC.ElementIndex {
        mainPane?.content.content ?? footerPane?.content.content ?? 0
    }
    @available(*, deprecated, renamed: "footerPane")
    var  footer: VC.ElementIndex? { nil }

    @available(*, deprecated, renamed: "mainScrollValue")
    var contentScrollValue: VC.Variable? { mainScrollValue}

}
