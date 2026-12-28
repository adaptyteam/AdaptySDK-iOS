//
//  Versions.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 11.08.2022.
//

import AdaptyUIBuilder
import Foundation

extension Adapty {
    public nonisolated static let SDKVersion = "4.10.0-SNAPSHOT.1"
    nonisolated static let fallbackFormatVersion = 12
    nonisolated static let adaptyAttributionVersion = 1

    nonisolated static let uiSchemaVersion = AdaptyUISchema.formatVersion
    nonisolated static let uiBuilderVersion = AdaptyUISchema.builderVersion
}

extension AdaptyOnboarding {
    nonisolated static let viewConfigurationVersion = "2.0.0"
}
