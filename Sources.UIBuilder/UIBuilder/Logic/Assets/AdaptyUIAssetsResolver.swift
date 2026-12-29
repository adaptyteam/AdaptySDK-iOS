//
//  AdaptyUIAssetsResolver.swift
//  AdaptyUIBuilder
//
//  Created by Alexey Goncharov on 1/16/25.
//

#if canImport(UIKit)

import SwiftUI
import UIKit

@available(*, deprecated, renamed: "AdaptyUIAsset")
public typealias AdaptyUICustomAsset = AdaptyUIAsset

@available(*, deprecated, renamed: "AdaptyUIFontAsset")
public typealias AdaptyUICustomFontAsset = AdaptyUIFontAsset

public protocol AdaptyUIAssetsResolver: Sendable {
    func asset(for id: String) -> AdaptyUIAsset?
}

extension [String: AdaptyUIAsset]: AdaptyUIAssetsResolver {
    public func asset(for id: String) -> AdaptyUIAsset? { self[id] }
}

package struct AdaptyUIDefaultAssetsResolver: AdaptyUIAssetsResolver {
    package init() {}

    package func asset(for id: String) -> AdaptyUIAsset? {
        guard let uiImage = UIImage(named: id) else { return nil }
        return .image(.uiImage(value: uiImage))
    }
}

@MainActor
public protocol AdaptyUIInternalFontsResolver: Sendable {
    func internalFont(for id: String, size: Double) -> UIFont?
}

@MainActor
extension AdaptyUIBuilder {
    static var internalFontsResolver: AdaptyUIInternalFontsResolver?

    public static func setInternalFontsResolver(_ resolver: AdaptyUIInternalFontsResolver?) {
        internalFontsResolver = resolver
    }
}

#endif
