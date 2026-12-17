//
//  AdaptyUIHeroContainerView.swift
//
//
//  Created by Aleksey Goncharov on 03.05.2024.
//
#if canImport(UIKit)

import SwiftUI

extension CoordinateSpace {
    static let adaptyHeroName = "adapty.container.hero"
}

private enum ScrollAnchor {
    static let contentTop = "adapty.hero.content.top"
    static let contentBottom = "adapty.hero.content.bottom"
    static let footerTop = "adapty.hero.footer.top"
    static let footerBottom = "adapty.hero.footer.bottom"
}

@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIHeroContainerView: View {
    @EnvironmentObject
    private var flowViewModel: AdaptyUIFlowViewModel
    @EnvironmentObject
    private var stateViewModel: AdaptyUIStateViewModel
    @EnvironmentObject
    private var eventBus: AdaptyUIEventBus
    @EnvironmentObject
    private var navigatorViewModel: AdaptyUINavigatorViewModel
    @Environment(\.adaptyScreenInstance)
    private var screenInstance: VS.ScreenInstance
    @Environment(\.adaptyScreenInstanceId)
    private var screenInstanceId: String?
    @Environment(\.adaptyScreenSize)
    private var screenSize: CGSize
    @Environment(\.adaptySafeAreaInsets)
    private var safeArea: EdgeInsets
    @Environment(\.adaptyElementPool)
    private var elementPool: [VC.Element]
    @State
    private var footerSize: CGSize = .zero
    @State
    private var drawFooterBackground = false

    var screen: VC.Screen

    var body: some View {
        GeometryReader { globalProxy in
            ScrollViewReader { scrollProxy in
                ZStack(alignment: .bottom) {
                    if let coverBox = screen.cover, let coverContent = coverBox.content {
                        ScrollView {
                            VStack(spacing: 0) {
                                coverView(
                                    coverBox,
                                    coverContent,
                                    nil
                                )
                                .id(ScrollAnchor.contentTop)

                                contentView(
                                    content: screen.content,
                                    coverBox: coverBox,
                                    globalProxy: globalProxy
                                )

                                Color.clear.frame(height: 0).id(ScrollAnchor.contentBottom)
                            }
                            .keyboardBottomPadding()
                            .scrollProgressTracker(
                                kind: .main,
                                coordinateSpaceName: CoordinateSpace.adaptyHeroName,
                                viewportHeight: globalProxy.size.height
                            )
                        }
                        .ignoresSafeArea()
                        .scrollIndicators(.hidden)
                        // The scroll axis has no height for the content, whatever the stacks in it
                        // propose. See `AdaptyUIUnspecifiedProposalAxesKey`.
                        .declaringProposal(.vertical, unspecified: true)
                        .scrollToFocusedField(using: scrollProxy, stateViewModel: stateViewModel)
                        .onChange(of: stateViewModel.scrollCommand) { command in
                            guard let command, command.instanceId == screenInstance.id, command.kind == .content else { return }
                            withAnimation {
                                scrollProxy.scrollTo(
                                    command.value == .start ? ScrollAnchor.contentTop : ScrollAnchor.contentBottom,
                                    anchor: command.value == .start ? .top : .bottom
                                )
                            }
                        }
                    } else {
                        Rectangle()
                            .hidden()
                            .onAppear {
                                flowViewModel.reportDidReceiveError(
                                    .wrongComponentType("screen.cover")
                                )
                            }
                    }

                    if let footer = screen.footer {
                        footerView(footer, globalProxy: globalProxy, scrollProxy: scrollProxy)
                            .onGeometrySizeChange { footerSize = $0 }
                    }

                }
                .coordinateSpace(name: CoordinateSpace.adaptyHeroName)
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
        .coordinateSpace(name: CoordinateSpace.adaptyGlobalName)
    }

    @ViewBuilder
    func coverView(
        _ box: VC.Box,
        _ content: VC.ElementIndex,
        _ properties: VC.Element.Properties?
    ) -> some View {
        let height: CGFloat = {
            if let boxHeight = box.height, case let .fixed(unit) = boxHeight {
                return unit.points(
                    screenSize: screenSize.height,
                    safeAreaStart: safeArea.top,
                    safeAreaEnd: safeArea.bottom
                )
            } else {
                return 0.0
            }
        }()

        GeometryReader { p in
            let minY = p.frame(in: .named(CoordinateSpace.adaptyHeroName)).minY
            let height = p.size.height
            let isScrollingDown = minY > 0
            let isScrollingUp = minY < 0
            let scale = height > 0.0 ? max(1.0, 1.0 + minY / height) : 1.0

            AdaptyUIElementView(
                content,
                screenHolderBuilder: { EmptyView() }
            )
            .frame(
                width: p.size.width,
                height: {
                    if isScrollingDown {
                        return height + minY
                    } else {
                        return height
                    }
                }()
            )
            .scaleEffect(x: scale, y: scale, anchor: .center)
            .clipped()
            .offset(
                y: {
                    if isScrollingUp {
                        return -minY / 2.0
                    } else if isScrollingDown {
                        return -minY
                    } else {
                        return 0.0
                    }
                }()
            )
        }
        .frame(height: height)
        // The cover has a height of its own, though it scrolls with the content.
        .declaringProposal(.vertical, unspecified: false)
    }

    @State
    private var playOnAppearAnimations: [VC.Animation] = []
    @State
    private var lastProcessedSequence: UInt = 0

    @ViewBuilder
    func contentView(
        content: VC.ElementIndex,
        coverBox: VC.Box,
        globalProxy: GeometryProxy
    ) -> some View {
        if let element = elementPool[safe: content] {
            let bottomOverscrollHeight = screenSize.height
            let properties = element.properties
            let offsetY = properties?.offset?.y.points(
                screenSize: screenSize.width,
                safeAreaStart: safeArea.leading,
                safeAreaEnd: safeArea.trailing
            ) ?? 0.0

            VStack(spacing: 0) {
                AdaptyUIElementWithoutPropertiesView(
                    element,
                    playAnimations: $playOnAppearAnimations,
                    screenHolderBuilder: { EmptyView() }
                )
                .withScreenSizeAboveFooter(footerSize.height)

                FooterVerticalFillerView(height: footerSize.height) { frame in
                    withAnimation {
                        drawFooterBackground = frame.maxY > globalProxy.size.height + globalProxy.safeAreaInsets.bottom
                    }
                }
            }
            .padding(.bottom, bottomOverscrollHeight - offsetY)
            .animatableDecorator(
                properties?.decorator,
                play: $playOnAppearAnimations,
                includeBackground: true
            )
            .animatableProperties(properties, play: $playOnAppearAnimations)
            .padding(properties?.padding)
            .padding(.bottom, offsetY - bottomOverscrollHeight)
            .onAppear {
                // Arming path: replay only sticky lifecycle events.
                consumeAndProcessPendingEvents(properties: properties, includeCustom: false)
            }
            .onChange(of: eventBus.revision) { _ in
                consumeAndProcessPendingEvents(properties: properties)
            }
        } else {
            AdaptyUIUnknownElementView(value: "missing_element_\(content)")
        }
    }

    private func consumeAndProcessPendingEvents(
        properties: VC.Element.Properties?,
        includeCustom: Bool = true
    ) {
        guard let properties, properties.eventHandlers.isNotEmpty else { return }

        let pending = eventBus.consumePending(
            afterSequence: lastProcessedSequence,
            screenInstanceId: screenInstanceId,
            currentTopScreenInstanceId: navigatorViewModel.currentScreenInstanceIfSingle?.id,
            includeCustom: includeCustom
        )

        for event in pending {
            let combinedAnimations = properties.eventHandlers
                .filter { $0.triggers.contains { $0.events.contains(event.eventId) } }
                .flatMap(\.animations)

            guard !combinedAnimations.isEmpty else { continue }
            Log.ui.verbose("#EventBus# fire \(event.eventId) seq=\(event.sequence) hero")

            if playOnAppearAnimations == combinedAnimations {
                playOnAppearAnimations = []
                DispatchQueue.main.async {
                    playOnAppearAnimations = combinedAnimations
                }
            } else {
                playOnAppearAnimations = combinedAnimations
            }
        }

        if !includeCustom {
            // Arming: skip custom events published before this view mounted.
            lastProcessedSequence = eventBus.lastSequence
        } else if let last = pending.last {
            lastProcessedSequence = last.sequence
        }
    }

    @ViewBuilder
    private func footerView(
        _ element: VC.ElementIndex,
        globalProxy: GeometryProxy,
        scrollProxy: ScrollViewProxy
    ) -> some View {
        if footerSize.height >= globalProxy.size.height {
            ScrollView {
                VStack(spacing: 0) {
                    AdaptyUIElementView(
                        element,
                        screenHolderBuilder: { EmptyView() },
                        drawDecoratorBackground: drawFooterBackground
                    )
                    .id(ScrollAnchor.footerTop)
                    .keyboardBottomPadding()
                    .scrollProgressTracker(kind: .footer, coordinateSpaceName: CoordinateSpace.adaptyHeroName, viewportHeight: globalProxy.size.height)

                    Color.clear.frame(height: 0).id(ScrollAnchor.footerBottom)
                }
            }
            .scrollIndicators(.hidden)
            // The scroll axis has no height for the content, whatever the stacks in it
            // propose. See `AdaptyUIUnspecifiedProposalAxesKey`.
            .declaringProposal(.vertical, unspecified: true)
            .scrollToFocusedField(using: scrollProxy, stateViewModel: stateViewModel)
            .onChange(of: stateViewModel.scrollCommand) { command in
                guard let command, command.instanceId == screenInstance.id, command.kind == .footer else { return }
                withAnimation {
                    scrollProxy.scrollTo(
                        command.value == .start ? ScrollAnchor.footerTop : ScrollAnchor.footerBottom,
                        anchor: command.value == .start ? .top : .bottom
                    )
                }
            }
        } else {
            AdaptyUIElementView(
                element,
                screenHolderBuilder: { EmptyView() },
                drawDecoratorBackground: drawFooterBackground
            )
            .fixedSize(horizontal: false, vertical: true)
            .declaringProposal(.vertical, unspecified: true)
        }
    }
}

#endif
