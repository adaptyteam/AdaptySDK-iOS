//
//  AdaptyUIConfiguration.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 20.01.2023
//

import Foundation

package typealias VC = AdaptyUIConfiguration

public struct AdaptyUIConfiguration: Sendable {
    public let formatVersion: String
    public let id: String
    public let localizationId: LocaleId
    public let locale: Locale
    public let isRightToLeft: Bool
    public let environment: EnvironmentInfo

    let assets: [AssetIdentifier: Asset]
    let strings: [StringIdentifier: RichText]

    let navigators: [NavigatorIdentifier: Navigator]
    let screens: [ScreenType: Screen]
    let scripts: [String]
    let showPurchaseLoader: Bool
    let showRestoreLoader: Bool

    package let legacySelectedProducts: [String: String]?
}

extension AdaptyUIConfiguration: CustomStringConvertible {
    public var description: String {
        "(id: \(id), localizationId: \(localizationId), isRightToLeft: \(isRightToLeft))"
    }
}

extension VC {
    typealias ElementIndex = Int
}
