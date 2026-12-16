//
//  AdaptyUICustomElementContext.swift
//  AdaptyUIBuilder
//
//  Created by Alex Goncharov on 02/09/2026.
//

#if canImport(UIKit)

import Foundation
import SwiftUI

/// Access from the view of a custom element to the payload of that element and
/// to the flow around it.
///
/// Every channel is optional: a missing identifier yields a missing value, so
/// the app can tell an absent payload from an empty one and substitute its own
/// content. Values are read on every view build and always reflect the current
/// state of the flow.
@MainActor
public struct AdaptyUICustomElementContext {
    // consider adding getSelectedProduct + something

    private let element: VC.CustomElement
    private let screen: VS.ScreenInstance
    private let colorScheme: ColorScheme
    private let showsDebugPlaceholders: Bool

    /// Whether the flow currently lets this element act: the effective enabled
    /// state of its place in the flow. Experimental.
    @_spi(AdaptyCustomElementsHosting)
    public let isEnabled: Bool

    /// Version of the flow state this context was built for. Not exposed: it
    /// exists so that a context built after a state update differs from the
    /// previous one, which is what makes SwiftUI re-evaluate the app view built
    /// around it.
    private let stateRevision: UInt

    private let assetsViewModel: AdaptyUIAssetsViewModel
    private let stateViewModel: AdaptyUIStateViewModel
    private let productsViewModel: AdaptyUIProductsViewModel
    private let tagResolverViewModel: AdaptyUITagResolverViewModel

    init(
        element: VC.CustomElement,
        screen: VS.ScreenInstance,
        colorScheme: ColorScheme,
        showsDebugPlaceholders: Bool,
        isEnabled: Bool,
        stateRevision: UInt,
        assetsViewModel: AdaptyUIAssetsViewModel,
        stateViewModel: AdaptyUIStateViewModel,
        productsViewModel: AdaptyUIProductsViewModel,
        tagResolverViewModel: AdaptyUITagResolverViewModel
    ) {
        self.element = element
        self.screen = screen
        self.colorScheme = colorScheme
        self.showsDebugPlaceholders = showsDebugPlaceholders
        self.isEnabled = isEnabled
        self.stateRevision = stateRevision
        self.assetsViewModel = assetsViewModel
        self.stateViewModel = stateViewModel
        self.productsViewModel = productsViewModel
        self.tagResolverViewModel = tagResolverViewModel
    }

    /// What a hosted renderer would read differently: a change of it is forwarded as `update`.
    struct DeliveryKey: Equatable {
        let screenInstanceId: String
        let colorScheme: ColorScheme
        let showsDebugPlaceholders: Bool
        let isEnabled: Bool
        let stateRevision: UInt
    }

    var deliveryKey: DeliveryKey {
        .init(
            screenInstanceId: screen.id,
            colorScheme: colorScheme,
            showsDebugPlaceholders: showsDebugPlaceholders,
            isEnabled: isEnabled,
            stateRevision: stateRevision
        )
    }

    // MARK: - Assets

    /// Asset declared under `id` in the `assets` of the element, or the one the
    /// app substituted for it through `AdaptyUIAssetsResolver`.
    public func asset(_ id: String) -> AdaptyUIAsset? {
        guard let ref = element.assets?[id] else { return nil }
        return assetsViewModel.cache.asset(
            ref,
            mode: colorScheme.toVCMode,
            screen: screen
        )
    }

    /// View rendering the image declared under `id` in the `assets` of the
    /// element. Uses the media cache of the SDK and shows the preview of a
    /// remote image as a placeholder until the image is available.
    ///
    /// The image is resizable and imposes no aspect of its own: apply
    /// `.scaledToFit()`, `.aspectRatio(contentMode:)` or a frame on top, exactly
    /// as for any SwiftUI image.
    public func imageView(_ id: String) -> (some View)? {
        guard let ref = element.assets?[id] else {
            return AdaptyUIImageView?.none
        }
        return AdaptyUIImageView(
            .unresolvedAsset(.init(asset: ref, aspect: .stretch, tint: nil))
        )
    }

    // MARK: - Strings

    /// Localized string declared under `id` in the `strings` of the element,
    /// with tag values substituted and formatting preserved: color, font,
    /// background, strikethrough, underline, kerning and links.
    ///
    /// For the plain text alone use `String(value.characters)`.
    ///
    /// Text with no color in the configuration takes `fallbackColor`, and text
    /// with neither a font nor a size takes `fallbackFont`. Without them, such
    /// text is black at 15 pt, which suits the light background of a paywall but
    /// not a background of the app: pass `.primary` to follow the color scheme
    /// of the app.
    ///
    /// A link that runs an action of the flow is carried as a URL and runs when
    /// SwiftUI opens it through the `openURL` of the environment. Setting your
    /// own `openURL` around a `Text` showing this string makes your handler
    /// receive those URLs instead, and the action does not run; render the
    /// string with `textView(_:)` in that case.
    ///
    /// - Note: Inline images are carried as `NSTextAttachment` runs. A host
    ///   rendering this into `UILabel` or `UITextView` draws them; SwiftUI
    ///   `Text` drops attachments on every iOS version, so render the string
    ///   with `textView(_:)` when the configuration uses inline images.
    public func attributedString(
        _ id: String,
        fallbackColor: Color? = nil,
        fallbackFont: Font? = nil
    ) -> AttributedString? {
        guard let ref = element.strings?[id] else { return nil }

        let (richText, tagValues, productInfo) = assetsViewModel.resolvedText(
            ref,
            screen: screen,
            productsInfoProvider: productsViewModel
        )

        return richText.convertToAttributedString(
            defaultAttributes: nil,
            assetsCache: assetsViewModel.cache,
            stateViewModel: stateViewModel,
            tagValues: tagValues,
            internalTagResolver: nil,
            customTagResolver: tagResolverViewModel,
            productInfo: productInfo.resolver,
            colorScheme: colorScheme,
            screen: screen,
            showsDebugPlaceholders: showsDebugPlaceholders,
            fallbackColor: fallbackColor,
            fallbackFont: fallbackFont
        )
    }

    /// View rendering the localized string declared under `id` in the `strings`
    /// of the element, keeping its formatting, fonts and locale.
    ///
    /// Links of the string that run an action of the flow keep working when the
    /// app sets its own `openURL` around this view.
    public func textView(_ id: String) -> (some View)? { // TODO: consider removing
        element.strings?[id].map { ref in
            AdaptyUITextView(
                .init(
                    value: ref,
                    horizontalAlign: .leading,
                    maxRows: nil,
                    overflowMode: [],
                    defaultTextAttributes: nil
                )
            )
            .handlingActionURLs(stateViewModel: stateViewModel, screen: screen)
        }
    }

    // MARK: - Bindings and properties

    /// Returns the current value of the variable for the key passed to `byKey`,
    /// converted to the requested type.
    /// Supported types are Bool, Int32, UInt32, Double, String and arrays of
    /// these types.
    /// Returns nil if the value is missing, cannot be converted or an error occurs.
    /// Errors are written to the log.
    public func variableValue<T>(_: T.Type, byKey id: String) -> T? {
        guard let variable = element.bindings?[id] else { return nil }
        guard let type = T.self as? any JSValueRepresentable.Type else {
            Log.ui.error("custom element \(element.type):\(element.id) binding \(id) read error: unsupported type \(String(reflecting: T.self))")
            return nil
        }

        do {
            return try stateViewModel.stateHolder.current.getValue(
                type,
                variable: variable,
                screenInstance: screen
            ) as? T
        } catch {
            Log.ui.error("custom element \(element.type):\(element.id) binding \(id) read error: \(error)")
            return nil
        }
    }

    /// Current value of the binding declared under `id`, untyped: a Foundation
    /// value (`String`, `NSNumber`, array, dictionary) as JavaScript holds it.
    public func variableJSONValue(byKey id: String) -> Any? {
        guard let variable = element.bindings?[id] else { return nil }
        do {
            return try stateViewModel.stateHolder.current.getJSONValue(
                variable: variable,
                screenInstance: screen
            )
        } catch {
            Log.ui.error("custom element \(element.type):\(element.id) binding \(id) read error: \(error)")
            return nil
        }
    }

    // MARK: - Declared keys

    /// Keys the configuration declared in `assets`, `strings` and `bindings`,
    /// so a host can forward every channel without knowing them upfront.
    public var assetKeys: [String] { element.assets.map { Array($0.keys).sorted() } ?? [] }
    public var stringKeys: [String] { element.strings.map { Array($0.keys).sorted() } ?? [] }
    public var bindingKeys: [String] { element.bindings.map { Array($0.keys).sorted() } ?? [] }

    public var payloadJsonString: String? { element.payload }
    public var payloadJsonData: Data? { element.payload?.data(using: .utf8) }
    public var payloadDictionary: [String: Any]? {
        guard let data = payloadJsonData,
              let dictionary = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
        else { return nil }
        return dictionary
    }

    // MARK: - Messages

    /// Sends a message from this element to the flow.
    ///
    /// The script receives it as an SDK event carrying the screen instance, the
    /// `custom_id` and `custom_type` of this element and the arguments, and
    /// decides what to do with it — set a variable, fire flow events, anything
    /// else.
    ///
    /// Arguments cross into JavaScript as JSON: a string and a boolean stay
    /// themselves, every number becomes a JS number, `nil` and `NSNull` become
    /// `null`, arrays and nested dictionaries are carried through, and a value
    /// of any other type becomes `null`.
    public func sendMessage(_ arguments: [String: any Sendable]) {
        _ = dispatchMessage(arguments)
    }

    /// `sendMessage` with its outcome: `accepted` once handed to the script, `unavailable` when
    /// the hand-off failed (logged). No queue and no enabled gate: hosted sends add those.
    func dispatchMessage(_ arguments: [String: any Sendable]) -> AdaptySlotSendResult {
        dispatchMessage(arguments) { [stateViewModel] message in
            try stateViewModel.stateHolder.current.send(message: message)
        }
    }

    /// `handOff` delivers the built message to the script; a seam for tests.
    func dispatchMessage(
        _ arguments: [String: any Sendable],
        handOff: (VS.AppMessage) throws -> Void
    ) -> AdaptySlotSendResult {
        do {
            let message = try VS.AppMessage(
                id: Log.stamp,
                screenInstance: screen,
                customElement: element,
                payload: arguments
            )
            try handOff(message)
            return .accepted
        } catch {
            Log.ui.error(
                "custom element \(element.type):\(element.id) sendMessage error: \(error)"
            )
            return .unavailable
        }
    }
}

private extension AdaptyUIAssetsViewModel.ProductInfoContainer {
    var resolver: ProductResolver? {
        guard case let .found(resolver) = self else { return nil }
        return resolver
    }
}

#endif
