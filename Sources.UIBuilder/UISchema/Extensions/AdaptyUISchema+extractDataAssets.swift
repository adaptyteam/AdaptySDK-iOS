//
//  AdaptyUISchema+extractDataAssets.swift
//  AdaptyUIBuilder
//

import Foundation

// TODO: 5.3 ????
package struct AdaptyUIRemoteDataAsset: Sendable {
    let customType: String
    let customId: String
    let key: String
    let asset: AdaptyUIConfiguration.DataAsset
}

// TODO: 5.3 ????
extension AdaptyUISchema {
    // TODO: 5.3 ????
    // Data assets with a `url` that custom elements refer to by identifier, in
    // both color schemes. A reference through a variable has no value before
    // the flow runs, so it is not here.
    func extractRemoteDataAssets(forLocalId localeId: LocaleId) -> [AdaptyUIRemoteDataAsset] {
        guard customElements.contains(where: { $0.assets?.isEmpty == false }) else { return [] }
        let assets = ConfigurationBuilder.convertAssets_dont_use_private_function(assets, localization(by: localeId)?.assets)

        return customElements.flatMap { element in
            (element.assets ?? [:]).sorted { $0.key < $1.key }.flatMap { key, reference -> [AdaptyUIRemoteDataAsset] in
                guard case let .assetId(id) = reference else { return [] }
                return [VC.Mode.light, .dark].compactMap { mode in
                    guard case let .data(asset)? = assets[id + (mode.suffix ?? "")], asset.url != nil else { return nil }
                    return .init(customType: element.type, customId: element.id, key: key, asset: asset)
                }
            }
        }
    }
}
