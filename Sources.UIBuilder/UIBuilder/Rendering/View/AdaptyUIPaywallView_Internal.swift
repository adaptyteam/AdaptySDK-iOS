//
//  AdaptyUIPaywallView_Internal.swift
//  AdaptyUIBuilder
//
//  Created by Aleksey Goncharov on 17.06.2024.
//

#if canImport(UIKit)

import SwiftUI

@MainActor
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
package struct AdaptyUIPaywallView_Internal: View {
    @EnvironmentObject private var productsViewModel: AdaptyUIProductsViewModel

    private let showDebugOverlay: Bool
    private let showsDebugPlaceholders: Bool
    private let safeAreaOverride: EdgeInsets?
    private let interfaceOrientationOverride: VC.Orientation?

    /// Live interface orientation, kept up to date by
    /// `AdaptyUIInterfaceOrientationReader` (unless an override is provided).
    @State private var liveOrientation: VC.Orientation = .platformInitialGuess

    package init(
        showDebugOverlay: Bool,
        showsDebugPlaceholders: Bool,
        safeAreaOverride: EdgeInsets? = nil,
        interfaceOrientationOverride: VC.Orientation? = nil
    ) {
        self.showDebugOverlay = showDebugOverlay
        self.showsDebugPlaceholders = showsDebugPlaceholders
        self.safeAreaOverride = safeAreaOverride
        self.interfaceOrientationOverride = interfaceOrientationOverride
    }

    package var body: some View {
        GeometryReader { proxy in
            let safeArea = safeAreaOverride ?? proxy.safeAreaInsets
            let hostWidth = Self.hostWidth(
                proxyWidth: proxy.size.width,
                safeArea: safeArea,
                safeAreaOverridden: safeAreaOverride != nil
            )
            AdaptyUIFlowRendererView()
                .withScreenSize(
                    // An override is not taken out of the proxy's size: that size is the whole screen.
                    safeAreaOverride != nil ? proxy.size : CGSize(
                        width: proxy.size.width + safeArea.leading + safeArea.trailing,
                        height: proxy.size.height + safeArea.top + safeArea.bottom
                    )
                )
                .withInterfaceOrientation(interfaceOrientationOverride ?? liveOrientation)
                .withSafeArea(safeArea)
                .withDebugOverlayEnabled(showDebugOverlay)
                .withShowsDebugPlaceholders(showsDebugPlaceholders)
                .withCustomElementsHostWidth(hostWidth)
        }
        .background {
            // Only track live orientation when there is no explicit override.
            if interfaceOrientationOverride == nil {
                AdaptyUIInterfaceOrientationReader(orientation: $liveOrientation)
            }
        }
        .onAppear {
            productsViewModel.loadProductsIfNeeded()
        }
    }

    /// Width of the flow view, the host width of hosted custom elements. The proxy excludes the
    /// safe area unless it is overridden, in which case the proxy is the whole view.
    static func hostWidth(proxyWidth: CGFloat, safeArea: EdgeInsets, safeAreaOverridden: Bool) -> CGFloat {
        safeAreaOverridden ? proxyWidth : proxyWidth + safeArea.leading + safeArea.trailing
    }
}

#endif
