//
//  AdaptyUIAddonError.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

/// Reason an addon was not registered.
public enum AdaptyUIAddonError: Error, Equatable, Sendable {
    /// The addon is written for a version of the contract that this SDK does not support.
    /// Above `supported`, update the SDK; below it, update the addon.
    case unsupportedContractVersion(Int, supported: ClosedRange<Int>)
    /// Another registered addon already renders this `custom_type`.
    case customElementAlreadyRegistered(type: String)
    /// The addon lists this `custom_type` more than once.
    case duplicateCustomElement(type: String)
    /// The addon lists this format of data assets more than once.
    case duplicateDataAsset(id: String)
    /// Another registered addon already declares this format of data assets.
    case dataAssetAlreadyRegistered(id: String)
}

#endif
