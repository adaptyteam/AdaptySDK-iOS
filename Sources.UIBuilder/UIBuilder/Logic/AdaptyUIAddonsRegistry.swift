//
//  AdaptyUIAddonsRegistry.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import Foundation

@MainActor
package final class AdaptyUIAddonsRegistry {
    package static let shared = AdaptyUIAddonsRegistry()

    private struct Installed {
        let addon: any AdaptyUIAddon
        let resolvers: [String: any AdaptyUICustomElementsResolver]
        let policies: [String: AdaptyUIDataAssetCachePolicy]
    }

    private var installed: [Installed] = []

    init() {}

    package func install(_ addon: any AdaptyUIAddon) throws(AdaptyUIAddonError) {
        guard !installed.contains(where: { $0.addon === addon }) else { return }

        var resolvers: [String: any AdaptyUICustomElementsResolver] = [:]
        for info in addon.supportedCustomElements() {
            guard resolvers.updateValue(info.resolver, forKey: info.type) == nil else {
                throw .duplicateCustomElement(type: info.type)
            }
            guard owner(ofType: info.type) == nil else {
                throw .customElementAlreadyInstalled(type: info.type)
            }
        }

        var policies: [String: AdaptyUIDataAssetCachePolicy] = [:]
        for info in addon.supportedDataAssets() {
            guard policies.updateValue(info.caching, forKey: info.id) == nil else {
                throw .duplicateDataAsset(id: info.id)
            }
            guard !isDeclared(format: info.id) else {
                throw .dataAssetAlreadyInstalled(id: info.id)
            }
        }

        installed.append(.init(addon: addon, resolvers: resolvers, policies: policies))
    }

    func resolver(forType type: String) -> (any AdaptyUICustomElementsResolver)? {
        owner(ofType: type)?.resolvers[type]
    }

    /// Starts everything a loaded flow needs in advance and returns at once.
    /// Only formats declared by an installed addon are loaded; a format has one owner.
    func preload(_ assets: [AdaptyUIAddonDataAsset]) {
        for asset in assets where !isDeclared(format: asset.asset.format) {
            Log.prefetcher.verbose("data asset \(asset.asset.url?.absoluteString ?? "-") is not loaded in advance: no addon declares format \(asset.asset.format)")
        }

        for item in installed {
            var delegated: [AdaptyUIAddonDataAsset] = []
            for asset in assets {
                switch item.policies[asset.asset.format] {
                case .sdk:
                    store(asset)
                case .addon:
                    delegated.append(asset)
                case .some(.none), nil:
                    break
                }
            }
            if !delegated.isEmpty {
                Task { [addon = item.addon, delegated] in await addon.preloadDataAssets(delegated) }
            }
        }
    }

    private func store(_ asset: AdaptyUIAddonDataAsset) {
        guard let url = asset.asset.url else { return }
        MediaCache.storeData(url)
    }

    private func owner(ofType type: String) -> Installed? {
        installed.first { $0.resolvers[type] != nil }
    }

    private func isDeclared(format: String) -> Bool {
        installed.contains { $0.policies[format] != nil }
    }
}

#endif
