//
//  AdaptyUIFixedFrameModifier.swift
//
//
//  Created by Aleksey Goncharov on 16.05.2024.
//

#if canImport(UIKit)

import SwiftUI

typealias FrameAnimationValue = (
    width: VC.Unit?,
    height: VC.Unit?
)

typealias FrameAnimationRange = (
    start: FrameAnimationValue,
    end: FrameAnimationValue
)

struct AdaptyUIAnimatableFrameModifier: ViewModifier {
    private let box: VC.Box
    private var play: Binding<[VC.Animation]>

    @State private var animatedWidth: CGFloat?
    @State private var animatedHeight: CGFloat?

    @Environment(\.adaptyScreenSize)
    private var screenSize: CGSize
    @Environment(\.adaptySafeAreaInsets)
    private var safeArea: EdgeInsets
    @Environment(\.layoutDirection)
    private var layoutDirection: LayoutDirection

    @State private var animationTokens = Set<AdaptyUIAnimationToken>()

    init(
        box: VC.Box,
        play: Binding<[VC.Animation]>
    ) {
        self.box = box
        self.play = play
    }

    private func resolveDimensions() -> (width: CGFloat?, height: CGFloat?) {
        let resolvedWidth: CGFloat?
        let resolvedHeight: CGFloat?

        switch (box.width, box.height) {
        case (.fixed(let w), .fixed(let h)):
            resolvedWidth = animatedWidth ?? w.points(screenSize: screenSize.width, safeAreaStart: safeArea.leading, safeAreaEnd: safeArea.trailing)
            resolvedHeight = animatedHeight ?? h.points(screenSize: screenSize.height, safeAreaStart: safeArea.top, safeAreaEnd: safeArea.bottom)
        case (.fixed(let w), _):
            resolvedWidth = animatedWidth ?? w.points(screenSize: screenSize.width, safeAreaStart: safeArea.leading, safeAreaEnd: safeArea.trailing)
            resolvedHeight = animatedHeight
        case (_, .fixed(let h)):
            resolvedWidth = animatedWidth
            resolvedHeight = animatedHeight ?? h.points(screenSize: screenSize.height, safeAreaStart: safeArea.top, safeAreaEnd: safeArea.bottom)
        default:
            resolvedWidth = animatedWidth
            resolvedHeight = animatedHeight
        }

        return (resolvedWidth, resolvedHeight)
    }

    func body(content: Content) -> some View {
        let (width, height) = resolveDimensions()

        if width != nil || height != nil {
            let alignment = Alignment.from(
                horizontal: box.horizontalAlignment.swiftuiValue(with: layoutDirection),
                vertical: box.verticalAlignment.swiftuiValue
            )

            content
                // A fixed length, an animated one included, is the box's own:
                // along it the content is no item of a stack or a cell further up.
                .transformEnvironment(\.adaptyStackItemAxes) { axes in
                    if width != nil { axes.subtract([.width, .cellHorizontal]) }
                    if height != nil { axes.subtract([.height, .cellVertical]) }
                }
                .frame(
                    width: width,
                    height: height,
                    alignment: alignment
                )
                .onChange(of: play.wrappedValue) { startAnimations($0) }
                .onDisappear {
                    animationTokens.forEach { $0.invalidate() }
                    animationTokens.removeAll()
                }
        } else {
            content
                .onChange(of: play.wrappedValue) { startAnimations($0) }
                .onDisappear {
                    animationTokens.forEach { $0.invalidate() }
                    animationTokens.removeAll()
                }
        }
    }

    private func startAnimations(_ animations: [VC.Animation]) {
        guard !animations.isEmpty else { return }

        var tokens = Set<AdaptyUIAnimationToken>()

        for animation in animations {
            let timeline = animation.timeline
            switch animation.kind {
            case .box(let value):
                let frameAnimationRange: FrameAnimationRange?

                switch (value.width, value.height) {
                case (.some(let w), .some(let h)):
                    frameAnimationRange = (
                        start: (width: w.start, height: h.start),
                        end: (width: w.end, height: h.end)
                    )
                case (.none, .some(let h)):
                    frameAnimationRange = (
                        start: (width: nil, height: h.start),
                        end: (width: nil, height: h.end)
                    )
                case (.some(let w), .none):
                    frameAnimationRange = (
                        start: (width: w.start, height: nil),
                        end: (width: w.end, height: nil)
                    )
                case (.none, .none):
                    frameAnimationRange = nil
                }

                guard let range = frameAnimationRange else { break }

                if let startWidth = range.start.width {
                    animatedWidth = startWidth.points(.horizontal, screenSize, safeArea)
                }

                if let startHeight = range.start.height {
                    animatedHeight = startHeight.points(.vertical, screenSize, safeArea)
                }

                tokens.insert(
                    timeline.animate(
                        from: range.start,
                        to: range.end,
                        updateBlock: { v in
                            if let currentWidth = v.width {
                                animatedWidth = currentWidth.points(.horizontal, screenSize, safeArea)
                            }

                            if let currentHeight = v.height {
                                animatedHeight = currentHeight.points(.vertical, screenSize, safeArea)
                            }
                        }
                    )
                )

            default:
                break
            }
        }

        animationTokens = tokens
    }
}

extension View {
    @ViewBuilder
    func animatableFrame(
        box: VC.Box,
        play: Binding<[VC.Animation]>
    ) -> some View {
        modifier(
            AdaptyUIAnimatableFrameModifier(
                box: box,
                play: play
            )
        )
    }
}

#endif
