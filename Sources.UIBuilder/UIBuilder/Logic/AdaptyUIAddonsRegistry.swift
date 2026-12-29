//
//  AdaptyUIAddonsRegistry.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import Foundation

@MainActor
package final class AdaptyUIAddonsRegistry {
    package static let shared = AdaptyUIAddonsRegistry()

    /// Raise the upper bound when addons have to be adapted to a change of the API or of the
    /// behavior they rely on, and the lower one when older addons no longer work.
    static let supportedContractVersions = 1...1

    private struct Registered {
        let addon: any AdaptyUIAddon
        let resolvers: [String: any AdaptyUICustomElementsResolver]
        let policies: [String: AdaptyUIDataAssetCachePolicy]
    }

    private var registered: [Registered] = []

    init() {}

    package func register(_ addon: any AdaptyUIAddon) throws(AdaptyUIAddonError) {
        guard !registered.contains(where: { $0.addon === addon }) else { return }
        guard Self.supportedContractVersions.contains(addon.contractVersion) else {
            throw .unsupportedContractVersion(addon.contractVersion, supported: Self.supportedContractVersions)
        }

        var resolvers: [String: any AdaptyUICustomElementsResolver] = [:]
        for info in addon.supportedCustomElements() {
            guard resolvers.updateValue(info.resolver, forKey: info.type) == nil else {
                throw .duplicateCustomElement(type: info.type)
            }
            guard owner(ofType: info.type) == nil else {
                throw .customElementAlreadyRegistered(type: info.type)
            }
        }

        var policies: [String: AdaptyUIDataAssetCachePolicy] = [:]
        for info in addon.supportedDataAssets() {
            guard policies.updateValue(info.caching, forKey: info.id) == nil else {
                throw .duplicateDataAsset(id: info.id)
            }
            guard !isDeclared(format: info.id) else {
                throw .dataAssetAlreadyRegistered(id: info.id)
            }
        }

        registered.append(.init(addon: addon, resolvers: resolvers, policies: policies))
    }

    func resolver(forType type: String) -> (any AdaptyUICustomElementsResolver)? {
        owner(ofType: type)?.resolvers[type]
    }

    /// Starts everything a loaded flow needs in advance and returns at once.
    /// Only formats declared by a registered addon are loaded; a format has one owner.
    func preload(_ assets: [AdaptyUIDataAsset]) {
        for asset in assets where !isDeclared(format: asset.format) {
            Log.prefetcher.verbose("data asset \(asset.url?.absoluteString ?? "-") is not loaded in advance: no addon declares format \(asset.format)")
        }

        for item in registered {
            var delegated: [AdaptyUIDataAsset] = []
            for asset in assets {
                switch item.policies[asset.format] {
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

    private func store(_ asset: AdaptyUIDataAsset) {
        guard let url = asset.url else { return }
        MediaCache.storeData(url)
    }

    private func owner(ofType type: String) -> Registered? {
        registered.first { $0.resolvers[type] != nil }
    }

    private func isDeclared(format: String) -> Bool {
        registered.contains { $0.policies[format] != nil }
    }
}

#endif
