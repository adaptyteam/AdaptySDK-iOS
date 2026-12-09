//
//  VC.Screen.Pane.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 09.12.2026.
//


import Foundation

extension VC.Screen {
    struct Pane: Sendable {
        let background: [VC.AlignedElement]?
        let content: VC.AlignedElement
        let overlay: [VC.AlignedElement]?
        let scrollBehaviour: ScrollBehaviour
    }
}
