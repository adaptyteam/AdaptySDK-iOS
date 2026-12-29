//
//  AdaptyUIAddon.swift
//  AdaptyAddonKit
//

#if canImport(UIKit)

import Foundation

/// Ready-made renderer of one or more custom element types.
///
/// Register it once with `AdaptyUI.register(_:)`; the resolver of the app stays
/// as it is and keeps serving every other type.
///
/// Both lists are read when the addon is registered and must not change later.
@MainActor
public protocol AdaptyUIAddon: AnyObject {
    /// Version of the contract between the SDK and addons that this addon is written for. Currently 1.
    ///
    /// It changes when an addon has to be adapted, also when only the behavior of the
    /// SDK changes and the addon still compiles. The SDK does not register an addon
    /// whose version it does not support.
    ///
    /// Return a number, and change it only after adapting the addon.
    var contractVersion: Int { get }

    /// Custom element types the addon renders. A registered addon owns its
    /// types: the resolver of the app is not asked for them.
    func supportedCustomElements() -> [AdaptyUIAddonCustomElementInfo]

    /// Formats of data assets the addon works with, and who caches each of them.
    func supportedDataAssets() -> [AdaptyUIAddonDataAssetInfo]

    /// Called when a flow is loaded, with its assets in the formats declared as
    /// ``AdaptyUIDataAssetCachePolicy/addon``. The flow does not wait for it.
    func preloadDataAssets(_ assets: [AdaptyUIDataAsset]) async
}

public extension AdaptyUIAddon {
    func supportedDataAssets() -> [AdaptyUIAddonDataAssetInfo] { [] }
    func preloadDataAssets(_: [AdaptyUIDataAsset]) async {}
}

/// Custom element type together with its rendering.
public struct AdaptyUIAddonCustomElementInfo {
    /// `custom_type` of the element.
    public let type: String

    /// Builds the view of the element, or returns `nil` to decline it, for
    /// example when an asset it needs is missing; the fallback of the element
    /// is shown then. An app that does not register the addon can call it from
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
/// `fetchData(_:)` of the context works the same way under every policy.
public enum AdaptyUIDataAssetCachePolicy: Sendable {
    /// The SDK loads the bytes into its media cache.
    case sdk
    /// The SDK passes the asset to `preloadDataAssets(_:)` of the addon.
    case addon
    /// Nothing is loaded in advance.
    case none
}

#endif
