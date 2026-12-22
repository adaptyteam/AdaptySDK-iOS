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

    init(_ element: VC.CustomElement) {
        self.element = element
    }

    @Environment(\.colorScheme)
    private var colorScheme: ColorScheme
    @Environment(\.adaptyScreenInstance)
    private var screen: VS.ScreenInstance
    @Environment(\.adaptyShowsDebugPlaceholders)
    private var showsDebugPlaceholders: Bool
    @EnvironmentObject private var assetsViewModel: AdaptyUIAssetsViewModel
    @EnvironmentObject private var stateViewModel: AdaptyUIStateViewModel
    @EnvironmentObject private var productsViewModel: AdaptyUIProductsViewModel
    @EnvironmentObject private var tagResolverViewModel: AdaptyUITagResolverViewModel
    @EnvironmentObject private var customElementsViewModel: AdaptyUICustomElementsViewModel

    var body: some View {
        if let view = customElementsViewModel.view(forType: element.type, id: element.id, context: context) {
            // Identity by `custom_id` isolates elements from each other: without
            // it, two custom elements taking the same slot of the tree in turn
            // reuse one local state.
            view.id(element.id)
        } else {
            unservedBody
        }
    }

    @ViewBuilder
    private var unservedBody: some View {
        switch AdaptyUICustomElementSubstitute(
            for: element,
            assetsViewModel: assetsViewModel,
            mode: colorScheme.toVCMode,
            screen: screen,
            showsDebugPlaceholders: showsDebugPlaceholders
        ) {
        case let .element(fallback):
            AdaptyUIElementView(fallback, screenHolderBuilder: { EmptyView() })
                .onAppear { logUnserved() }
        case let .image(image):
            AdaptyUIImageView(.unresolvedAsset(image))
                .onAppear { logUnserved() }
        case let .video(video):
            AdaptyUIVideoView(video: video)
                .onAppear { logUnserved() }
        case .placeholder:
            // Colours are fixed rather than inherited: the placeholder has to be
            // readable over whatever the configuration draws behind it.
            Text("custom \(element.type):\(element.id)")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundColor(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color.red.opacity(0.7))
                .cornerRadius(6)
                .onAppear {
                    logUnserved()
                    logUnusableFallbackAsset()
                }
        case .empty:
            Color.clear
                .frame(width: 0, height: 0)
                .onAppear {
                    logUnserved()
                    logUnusableFallbackAsset()
                }
        }
    }

    private var context: AdaptyUICustomElementContext {
        .init(
            element: element,
            screen: screen,
            colorScheme: colorScheme,
            showsDebugPlaceholders: showsDebugPlaceholders,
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

    private func logUnusableFallbackAsset() {
        guard let id = element.fallbackAssetId else { return }
        Log.ui.warn("custom element \(element.type):\(element.id) fallback asset \(id) is neither an image nor a video, ignored")
    }
}

/// What is drawn in place of an element nobody serves, in order of priority.
@MainActor
enum AdaptyUICustomElementSubstitute {
    case element(VC.ElementIndex)
    case image(VC.Image)
    case video(VC.VideoPlayer)
    case placeholder
    case empty

    init(
        for element: VC.CustomElement,
        assetsViewModel: AdaptyUIAssetsViewModel,
        mode: VC.Mode,
        screen: VS.ScreenInstance,
        showsDebugPlaceholders: Bool
    ) {
        if let fallback = element.fallback {
            self = .element(fallback)
            return
        }

        if let id = element.fallbackAssetId {
            let asset = assetsViewModel.resolvedAsset(.assetId(id), mode: mode, screen: screen)
            if asset.asVideoAsset != nil {
                self = .video(.init(asset: .assetId(id), aspect: .fit, loop: true, actions: []))
                return
            }
            if asset.asImageAsset != nil {
                self = .image(.init(asset: .assetId(id), aspect: .fit, tint: nil))
                return
            }
        }

        self = showsDebugPlaceholders ? .placeholder : .empty
    }
}

#endif
