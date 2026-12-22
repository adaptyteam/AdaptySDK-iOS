//
//  VC.CustomElement.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 25.08.2026.
//

import Foundation

extension VC {
    struct CustomElement: Sendable, Identifiable {
        /// Tells declarations apart: two nodes may share `id` and `type` and differ in the rest.
        let declarationID = UUID()
        let id: String
        let type: String
        let assets: [String: AssetReference]? 
        let strings: [String: StringReference]?
        let bindings: [String: Variable]?
        let payload: String?
        let fallback: ElementIndex?
    }
}
