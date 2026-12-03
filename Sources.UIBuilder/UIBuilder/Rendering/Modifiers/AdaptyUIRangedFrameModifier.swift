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
                contentAtZero: self.stackItemAxes.flexAxes
            ) {
                content
            }
            .fixedSize(
                horizontal: wConstraints.shrink,
                vertical: hConstraints.shrink
            )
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
