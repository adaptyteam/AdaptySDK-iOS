//
//  AdaptyUIAddon.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import Foundation

/// Ready-made renderer of one or more custom element types.
///
/// Install it once with `AdaptyUI.install(_:)`; the resolver of the app stays
/// as it is and keeps serving every other type.
///
/// Both lists are read when the addon is installed and must not change later.
@MainActor
public protocol AdaptyUIAddon: AnyObject {
    /// Custom element types the addon renders. An installed addon owns its
    /// types: the resolver of the app is not asked for them.
    func supportedCustomElements() -> [AdaptyUIAddonCustomElementInfo]

    /// Formats of data assets the addon works with, and who caches each of them.
    func supportedDataAssets() -> [AdaptyUIAddonDataAssetInfo]

    /// Called when a flow is loaded, with its assets in the formats declared as
    /// ``AdaptyUIDataAssetCachePolicy/addon``. The flow does not wait for it.
    func preloadDataAssets(_ assets: [AdaptyUIAddonDataAsset]) async
}

public extension AdaptyUIAddon {
    func supportedDataAssets() -> [AdaptyUIAddonDataAssetInfo] { [] }
    func preloadDataAssets(_: [AdaptyUIAddonDataAsset]) async {}
}

/// Custom element type together with its rendering.
public struct AdaptyUIAddonCustomElementInfo {
    /// `custom_type` of the element.
    public let type: String

    /// Builds the view of the element, or returns `nil` to decline it, for
    /// example when an asset it needs is missing; the fallback of the element
    /// is shown then. An app that does not install the addon can call it from
    /// its own resolver.
    public let resolver: any AdaptyUICustomElementsResolver

    public init(type: String, resolver: any AdaptyUICustomElementsResolver) {
        self.type = type
        self.resolver = resolver
    }
}

public struct AdaptyUIAddonDataAssetInfo: Sendable {
    /// `format` of the data asset, compared exactly.
    public let id: String
    public let caching: AdaptyUIDataAssetCachePolicy

    public init(id: String, caching: AdaptyUIDataAssetCachePolicy) {
        self.id = id
        self.caching = caching
    }
}

/// What the SDK does with a remote data asset before the flow is shown.
///
/// `AdaptyUIBuilder.fetchData(_:)` works the same way under every policy.
public enum AdaptyUIDataAssetCachePolicy: Sendable {
    /// The SDK loads the bytes into its media cache.
    case sdk
    /// The SDK passes the asset to `preloadDataAssets(_:)` of the addon.
    case addon
    /// Nothing is loaded in advance.
    case none
}

/// Data asset of a custom element in the loaded flow.
public struct AdaptyUIAddonDataAsset: Sendable {
    /// `custom_type` of the element.
    public let customType: String
    /// `custom_id` of the element.
    public let customId: String
    /// Key of the asset in the `assets` of the element.
    public let key: String
    public let asset: AdaptyUIDataAsset

    public init(customType: String, customId: String, key: String, asset: AdaptyUIDataAsset) {
        self.customType = customType
        self.customId = customId
        self.key = key
        self.asset = asset
    }
}

/// Reason an addon was not installed.
public enum AdaptyUIAddonError: Error, Equatable, Sendable {
    /// Another installed addon already renders this `custom_type`.
    case customElementAlreadyInstalled(type: String)
    /// The addon lists this `custom_type` more than once.
    case duplicateCustomElement(type: String)
    /// The addon lists this format of data assets more than once.
    case duplicateDataAsset(id: String)
    /// Another installed addon already declares this format of data assets.
    case dataAssetAlreadyInstalled(id: String)
}

#endif
