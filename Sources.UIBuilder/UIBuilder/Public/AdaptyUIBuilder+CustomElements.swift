//
//  AdaptyUIBuilder+CustomElements.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import SwiftUI

@MainActor
extension AdaptyUIBuilder {
    package private(set) static var customElementsResolver: (any AdaptyUICustomElementsResolver)?

    /// Resolver used by every flow that does not carry its own. The public
    /// entry point is `AdaptyUI.setCustomElementsResolver(_:)`: this module is
    /// exported only because the public API of `AdaptyUI` names its types.
    package static func setCustomElementsResolver(_ resolver: (any AdaptyUICustomElementsResolver)?) {
        customElementsResolver = resolver
    }
}

#endif
