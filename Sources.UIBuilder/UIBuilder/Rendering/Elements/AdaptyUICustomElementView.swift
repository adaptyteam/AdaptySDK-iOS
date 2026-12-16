//
//  AdaptyUICustomElementView.swift
//  AdaptyUIBuilder
//
//  Created by Alex Goncharov on 02/09/2026.
//

#if canImport(UIKit)

import SwiftUI

/// Renders a custom element with the view supplied by the app.
///
/// Observing the view models here is what makes the app view rebuild on flow
/// state updates without the app subscribing to anything.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUICustomElementView: View {
    private let element: VC.CustomElement
    private let widthSource: AdaptySlotWidthSource

    init(_ element: VC.CustomElement, widthSource: AdaptySlotWidthSource = .unknown) {
        self.element = element
        self.widthSource = widthSource
    }

    @Environment(\.colorScheme)
    private var colorScheme: ColorScheme
    @Environment(\.adaptyScreenInstance)
    private var screen: VS.ScreenInstance
    @Environment(\.adaptyShowsDebugPlaceholders)
    private var showsDebugPlaceholders: Bool
    @Environment(\.isEnabled)
    private var isEnabled: Bool
    @Environment(\.adaptyCustomElementsHostWidth)
    private var hostWidth: CGFloat?
    @EnvironmentObject private var assetsViewModel: AdaptyUIAssetsViewModel
    @EnvironmentObject private var stateViewModel: AdaptyUIStateViewModel
    @EnvironmentObject private var productsViewModel: AdaptyUIProductsViewModel
    @EnvironmentObject private var tagResolverViewModel: AdaptyUITagResolverViewModel
    @EnvironmentObject private var customElementsViewModel: AdaptyUICustomElementsViewModel

    var body: some View {
        let registry = customElementsViewModel.hostedElements
        let occurrence = HostedElementOccurrence(screenInstanceId: screen.id, customType: element.type, customId: element.id)
        // D1: a composite that surrendered this occurrence is skipped before any hosted node is built.
        let surrendered = registry.surrenderedClaimants(of: occurrence)
        switch customElementsViewModel.resolveCustomElement(
            type: element.type,
            id: element.id,
            context: context,
            surrendered: surrendered
        ) {
        case let .ordinary(view):
            // Identity by `custom_id` isolates elements from each other: without
            // it, two custom elements taking the same slot of the tree in turn
            // reuse one local state.
            // A composite reached through a foreign resolver lands here with its
            // standalone hosting view: no authored fallback, no surrender latch.
            view.id(element.id)
        case let .hosted(factory, claimant):
            AdaptyUIHostedElementSlot(
                source: .occurrence(registry, occurrence, claimant: claimant),
                factory: factory,
                context: context,
                hostWidth: hostWidth,
                widthSource: widthSource,
                fallback: element.fallback.map(fallbackView)
            )
            // Keyed by occurrence for the same reason as above: another element or screen
            // instance taking this position gets its own slot, sizing and attachment. The
            // claimant is part of the key: after a surrender a nested composite claiming the
            // occurrence gets a fresh slot instead of the surrendered one's ended attachment.
            .id(HostedSlotIdentity(occurrence: occurrence, claimant: claimant))
        case .unserved:
            // A surrendered occurrence was served: its fallback is expected, not a configuration gap.
            unservedBody(logsUnserved: surrendered.isEmpty)
        }
    }

    /// The same view in the hosted slot (before the first usable frame) and after a surrender, so
    /// both lay out alike.
    private func fallbackView(_ index: VC.ElementIndex) -> AnyView {
        AnyView(AdaptyUIElementView(index, screenHolderBuilder: { EmptyView() }))
    }

    @ViewBuilder
    private func unservedBody(logsUnserved: Bool) -> some View {
        if let fallback = element.fallback {
            fallbackView(fallback)
                .onAppear { if logsUnserved { logUnserved() } }
        } else if showsDebugPlaceholders {
            // Colours are fixed rather than inherited: the placeholder has to be
            // readable over whatever the configuration draws behind it.
            Text("custom \(element.type):\(element.id)")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundColor(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.7))
                .cornerRadius(6)
                .onAppear { if logsUnserved { logUnserved() } }
        } else {
            Color.clear
                .frame(width: 0, height: 0)
                .onAppear { if logsUnserved { logUnserved() } }
        }
    }

    private var context: AdaptyUICustomElementContext {
        .init(
            element: element,
            screen: screen,
            colorScheme: colorScheme,
            showsDebugPlaceholders: showsDebugPlaceholders,
            isEnabled: isEnabled,
            stateRevision: stateViewModel.stateRevision,
            assetsViewModel: assetsViewModel,
            stateViewModel: stateViewModel,
            productsViewModel: productsViewModel,
            tagResolverViewModel: tagResolverViewModel
        )
    }

    private func logUnserved() {
        Log.ui.warn("custom element \(element.type):\(element.id) is not served by a resolver")
    }
}

#endif
