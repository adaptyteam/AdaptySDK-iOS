//
//  VC.Box.Length.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 25.03.2024
//

import Foundation

extension VC.Box {
    enum Length: Sendable {
        case fixed(VC.Unit)
        case fill(min: VC.Unit?, max: VC.Unit?)
        case hug(min: VC.Unit?, max: VC.Unit?)
        case unknown(min: VC.Unit?, max: VC.Unit?)

        @available(*, deprecated)
        case flexible(min: VC.Unit?, max: VC.Unit?)

        @available(*, deprecated)
        case shrinkable(min: VC.Unit, max: VC.Unit?)

        @available(*, deprecated)
        case fillMax
    }
}
