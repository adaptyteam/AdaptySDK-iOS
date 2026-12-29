//
//  AdaptyUIFlowCustomElementContext.swift
//  AdaptyUIBuilder
//
//  Created by Alex Goncharov on 02/09/2026.
//

#if canImport(UIKit)

import Foundation
import SwiftUI

/// What the view of a custom element gets for ``AdaptyUICustomElementContext``.
@MainActor
struct AdaptyUIFlowCustomElementContext: AdaptyUICustomElementContext {
    private let element: VC.CustomElement
    private let screen: VS.ScreenInstance
    private let colorScheme: ColorScheme
    private let showsDebugPlaceholders: Bool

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
        self.stateRevision = stateRevision
        self.assetsViewModel = assetsViewModel
        self.stateViewModel = stateViewModel
        self.productsViewModel = productsViewModel
        self.tagResolverViewModel = tagResolverViewModel
    }

    // MARK: - Assets

    func asset(_ id: String) -> AdaptyUIAsset? {
        guard let ref = element.assets?[id] else { return nil }
        return assetsViewModel.cache.asset(
            ref,
            mode: colorScheme.toVCMode,
            screen: screen
        )
    }

    func imageView(_ id: String) -> AnyView? {
        element.assets?[id].map { ref in
            AnyView(AdaptyUIImageView(
                .unresolvedAsset(.init(asset: ref, aspect: .stretch, tint: nil, playback: nil))
            ))
        }
    }

    // MARK: - Strings

    func attributedString(
        _ id: String,
        fallbackColor: Color?,
        fallbackFont: Font?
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

    func textView(_ id: String) -> AnyView? { // TODO: consider removing
        element.strings?[id].map { ref in
            AnyView(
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
            )
        }
    }

    // MARK: - Bindings and properties

    func variableValue<T>(_: T.Type, byKey id: String) -> T? {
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

    var payloadJsonString: String? { element.payload }

    // MARK: - Messages

    func sendMessage(_ arguments: [String: any Sendable]) {
        do {
            let message = try VS.AppMessage(
                id: Log.stamp,
                screenInstance: screen,
                customElement: element,
                payload: arguments
            )

            try stateViewModel.stateHolder.current.send(
                message: message
            )
        } catch {
            Log.ui.error(
                "custom element \(element.type):\(element.id) sendMessage error: \(error)"
            )
        }
    }

    // MARK: - Services of the SDK

    func fetchData(_ url: URL) async throws -> Data {
        try await AdaptyUIBuilder.fetchData(url)
    }

    func firstAppearOnScreenProbe(perform action: @escaping @MainActor () -> Void) -> AnyView {
        AnyView(Color.clear.onFirstAppearOnScreen(perform: action).accessibilityHidden(true))
    }
}

private extension AdaptyUIAssetsViewModel.ProductInfoContainer {
    var resolver: ProductResolver? {
        guard case let .found(resolver) = self else { return nil }
        return resolver
    }
}

#endif
