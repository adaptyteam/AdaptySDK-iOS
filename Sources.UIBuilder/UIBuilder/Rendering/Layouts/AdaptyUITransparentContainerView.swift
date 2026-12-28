//
//  AdaptyUITransparentContainerView.swift
//
//
//  Created by Aleksey Goncharov on 03.05.2024.
//

#if canImport(UIKit)

import SwiftUI

private enum ScrollAnchor {
    static let footerTop = "adapty.transparent.footer.top"
    static let footerBottom = "adapty.transparent.footer.bottom"
}

@MainActor
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUITransparentContainerView: View {
    var screen: VC.Screen

    @EnvironmentObject var stateViewModel: AdaptyUIStateViewModel
    @Environment(\.adaptyScreenInstance) var screenInstance: VS.ScreenInstance

    @State var footerSize: CGSize = .zero

    @ViewBuilder
    private func scrollableFooterView(
        _ element: VC.ElementIndex,
        globalProxy: GeometryProxy,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        let additionalTopPadding = globalProxy.size.height
            - footerSize.height
            + globalProxy.safeAreaInsets.top
            + globalProxy.safeAreaInsets.bottom

        ScrollView {
            VStack(spacing: 0) {
                AdaptyUIElementView(
                    element,
                    screenHolderBuilder: { EmptyView() }
                )
                .fixedSize(horizontal: false, vertical: true)
                .id(ScrollAnchor.footerTop)
                .onGeometrySizeChange { footerSize = $0 }
                .padding(.top, additionalTopPadding > 0.0 ? additionalTopPadding : nil)
                .keyboardBottomPadding()
                .scrollProgressTracker(kind: .footer, coordinateSpaceName: "adapty.container.transparent", viewportHeight: globalProxy.size.height)

                Color.clear.frame(height: 0).id(ScrollAnchor.footerBottom)
            }
        }
        .scrollIndicators(.hidden)
        // The scroll axis has no height for the content, whatever the stacks in it
        // propose. See `AdaptyUIUnspecifiedProposalAxesKey`.
        .declaringProposal(.vertical, unspecified: true)
        .scrollToFocusedField(using: scrollProxy, stateViewModel: stateViewModel)
        .onAppear {
            DispatchQueue.main.async {
                scrollProxy.scrollTo(ScrollAnchor.footerBottom, anchor: .bottom)
            }
        }
        // The top padding follows the container size, the scroll position does not:
        // pin the footer to its end again, as on appear. Only the width counts: the
        // keyboard changes the height alone, and the footer must stay where the
        // focused field put it after the keyboard goes away. A field still focused
        // keeps its own position (`scrollToFocusedField`).
        .onChange(of: globalProxy.size.width) { _ in
            guard stateViewModel.focusedId == nil else { return }
            DispatchQueue.main.async {
                scrollProxy.scrollTo(ScrollAnchor.footerBottom, anchor: .bottom)
            }
        }
        .onChange(of: stateViewModel.scrollCommand) { command in
            guard let command, command.instanceId == screenInstance.id, command.kind == .footer else { return }
            withAnimation {
                scrollProxy.scrollTo(
                    command.value == .start ? ScrollAnchor.footerTop : ScrollAnchor.footerBottom,
                    anchor: command.value == .start ? .top : .bottom
                )
            }
        }
    }

    var body: some View {
        GeometryReader { p in
            ScrollViewReader { scrollProxy in
                ZStack(alignment: .bottom) {
                    AdaptyUIElementView(
                        screen.content,
                        screenHolderBuilder: { EmptyView() }
                    )

                    if let footer = screen.footer {
                        scrollableFooterView(
                            footer,
                            globalProxy: p,
                            scrollProxy: scrollProxy
                        )
                    }

                }
                .ignoresSafeArea()
                .background {
                    if let background = screen.background {
                        AdaptyUIBackgroundElementsView(
                            backgrounds: background,
                            screenHolderBuilder: { EmptyView() }
                        )
                    }
                }
                .overlay {
                    if let overlay = screen.overlay {
                        AdaptyUIOverlayElementsView(
                            overlays: overlay,
                            screenHolderBuilder: { EmptyView() }
                        )
                    }
                }
            }
        }
        .coordinateSpace(name: "adapty.container.transparent")
    }
}

#endif
