//
//  AdaptyUIRangedFrameModifier.swift
//
//
//  Created by Aleksey Goncharov on 16.05.2024.
//

#if canImport(UIKit)

import SwiftUI

extension Double {
    var cgFloatValue: CGFloat { CGFloat(self) }
    fileprivate var nonZero: Double? { self == 0 ? nil : self }
}

@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIRangedFrameModifier: ViewModifier {
    typealias Constraints = (min: Double?, max: Double?, shrink: Bool)

    @Environment(\.adaptyScreenSize)
    private var screenSize: CGSize
    @Environment(\.adaptySafeAreaInsets)
    private var safeArea: EdgeInsets
    @Environment(\.layoutDirection)
    private var layoutDirection: LayoutDirection
    @Environment(\.adaptyElementPool)
    private var elementPool: [VC.Element]
    /// The hosted custom element right inside this box shows its content. Until then,
    /// and after a surrender, the box holds an ordinary fallback and frames it as such.
    @State private var showsHostedContent = false

    var box: VC.Box
    /// The axes along which the box is an item of a stack.
    var stackItemAxes: AdaptyUIStackItemAxes = []

    private func constraints(
        for lenght: VC.Box.Length?,
        stackItem: Bool,
        screenSize: CGFloat,
        safeAreaStart: Double,
        safeAreaEnd: Double
    ) -> Constraints {
        switch lenght {
        case let .flexible(min, max):
            (
                min: min?.points(
                    screenSize: screenSize,
                    safeAreaStart: safeAreaStart,
                    safeAreaEnd: safeAreaEnd
                ),
                max: max?.points(
                    screenSize: screenSize,
                    safeAreaStart: safeAreaStart,
                    safeAreaEnd: safeAreaEnd
                ),
                false
            )
        case let .shrinkable(min, max):
            (
                // `fixedSize` already gives the content its own length on this axis,
                // so a zero `min` bounds nothing and needs no frame.
                min: min.points(
                    screenSize: screenSize,
                    safeAreaStart: safeAreaStart,
                    safeAreaEnd: safeAreaEnd
                ).nonZero,
                max: max?.points(
                    screenSize: screenSize,
                    safeAreaStart: safeAreaStart,
                    safeAreaEnd: safeAreaEnd
                ),
                true
            )
        // `fill_max` is the parent's length, whatever the content's: a zero `min`
        // makes the box take the proposal even when the content is longer, so the
        // overflow follows the box's alignment instead of growing the box.
        // Along a native stack the box grows with its content instead: the stack
        // takes what an item answers for what the item used, and gives the rest
        // to the others. See `AdaptyUIStackItemAxes`.
        case .fillMax: (min: stackItem ? nil : 0, max: .infinity, false)
        default: (min: nil, max: nil, false)
        }
    }

    func body(content: Content) -> some View {
        let wConstraints = self.constraints(
            for: self.box.width,
            stackItem: self.stackItemAxes.contains(.horizontal),
            screenSize: self.screenSize.width,
            safeAreaStart: self.safeArea.leading,
            safeAreaEnd: self.safeArea.trailing
        )
        let hConstraints = self.constraints(
            for: self.box.height,
            stackItem: self.stackItemAxes.contains(.vertical),
            screenSize: self.screenSize.height,
            safeAreaStart: self.safeArea.top,
            safeAreaEnd: self.safeArea.bottom
        )

        self.framed(content, wConstraints, hConstraints)
            .declaringProposal(.horizontal, unspecified: self.unspecifiedProposal(self.box.width))
            .declaringProposal(.vertical, unspecified: self.unspecifiedProposal(self.box.height))
            .declaringHug(.horizontal, self.hugs(wConstraints))
            .declaringHug(.vertical, self.hugs(hConstraints))
    }

    /// A `shrink` length proposes no length to the content — that is what
    /// `fixedSize` does — and a fixed one hands its own down. `min` and `max` clamp
    /// the box's proposal and pass no length on where it has none, so they declare
    /// nothing, as an unconstrained axis does. See `AdaptyUIUnspecifiedProposalAxesKey`.
    private func unspecifiedProposal(_ length: VC.Box.Length?) -> Bool? {
        switch length {
        case .shrinkable: true
        case .fixed: false
        default: nil
        }
    }

    /// A `shrink` length hugs the content, any other constraint on the axis ends
    /// the hug of a box further up. See `AdaptyUIHuggedAxesKey`.
    private func hugs(_ constraints: Constraints) -> Bool? {
        if constraints.shrink {
            true
        } else if constraints.min != nil || constraints.max != nil {
            false
        } else {
            nil
        }
    }

    @ViewBuilder
    private func framed(
        _ content: Content,
        _ wConstraints: Constraints,
        _ hConstraints: Constraints
    ) -> some View {
        if wConstraints.min == nil && wConstraints.max == nil && wConstraints.shrink == false &&
            hConstraints.min == nil && hConstraints.max == nil && hConstraints.shrink == false
        {
            content
        } else if wConstraints.min == nil && wConstraints.max == nil &&
            hConstraints.min == nil && hConstraints.max == nil
        {
            content
                .fixedSize(
                    horizontal: wConstraints.shrink,
                    vertical: hConstraints.shrink
                )
        } else {
            AdaptyUIBoxFrameLayout(
                minWidth: wConstraints.min?.cgFloatValue,
                maxWidth: wConstraints.max?.cgFloatValue,
                minHeight: hConstraints.min?.cgFloatValue,
                maxHeight: hConstraints.max?.cgFloatValue,
                alignment: UnitPoint(
                    x: self.box.horizontalAlignment.anchorFraction(with: self.layoutDirection),
                    y: self.box.verticalAlignment.anchorFraction
                ),
                contentAtZero: self.stackItemAxes.flexAxes,
                keepsMeasuredWidth: self.showsHostedContent
            ) {
                content
            }
            .onHostedContentChange(of: self.elementPool.customElement(in: self.box)) { self.showsHostedContent = $0 }
            .fixedSize(
                horizontal: wConstraints.shrink,
                vertical: hConstraints.shrink
            )
        }
    }
}

/// The ids of the hosted custom elements that show their content, not the fallback.
struct AdaptyUIShownHostedElementsKey: PreferenceKey {
    static let defaultValue: Set<String> = []
    static func reduce(value: inout Set<String>, nextValue: () -> Set<String>) { value.formUnion(nextValue()) }
}

private extension [VC.Element] {
    /// The id of the custom element in `box`, with nothing but boxes in between.
    func customElement(in box: VC.Box) -> String? {
        var content = box.content
        while let index = content, case let .box(inner, _)? = self[safe: index] { content = inner.content }
        guard let index = content, case let .custom(custom, _)? = self[safe: index] else { return nil }
        return custom.id
    }
}

private extension View {
    @ViewBuilder
    func onHostedContentChange(of id: String?, _ action: @escaping @MainActor (Bool) -> Void) -> some View {
        if let id {
            onPreferenceChange(AdaptyUIShownHostedElementsKey.self) { @Sendable shown in
                MainActor.assumeIsolated { action(shown.contains(id)) }
            }
        } else {
            self
        }
    }
}

extension View {
    @available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
    func rangedFrame(box: VC.Box, stackItemAxes: AdaptyUIStackItemAxes = []) -> some View {
        modifier(AdaptyUIRangedFrameModifier(box: box, stackItemAxes: stackItemAxes))
    }
}

#endif
