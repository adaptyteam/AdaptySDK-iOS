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
}

@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIRangedFrameModifier: ViewModifier {
    @Environment(\.adaptyScreenSize)
    private var screenSize: CGSize
    @Environment(\.adaptySafeAreaInsets)
    private var safeArea: EdgeInsets
    @Environment(\.layoutDirection)
    private var layoutDirection: LayoutDirection
    @Environment(\.adaptyFlexAxis)
    private var flexAxis: AdaptyUIFlexAxis?

    var box: VC.Box
    /// The axes along which the box is an item of a stack.
    var stackItemAxes: AdaptyUIStackItemAxes = []
    /// The axes on which a `fill` box takes the length its stack's other items
    /// set, see `AdaptyUIStackView`.
    var stretchAxes: Axis.Set = []

    /// The sizing of one axis, `nil` where the box takes its content's answer to
    /// the proposal: no length (`auto`) or a fixed one (applied elsewhere). A
    /// `hug`, with bounds or without, measures the content's own size.
    /// A `sizing` this version does not know is rendered as `hug`.
    private func sizing(
        for length: VC.Box.Length?,
        screenSize: CGFloat,
        safeAreaStart: Double,
        safeAreaEnd: Double
    ) -> AdaptyUIBoxFrameLayout.Sizing? {
        func points(_ unit: VC.Unit?) -> CGFloat? {
            unit?.points(
                screenSize: screenSize,
                safeAreaStart: safeAreaStart,
                safeAreaEnd: safeAreaEnd
            ).cgFloatValue
        }
        switch length {
        case nil, .fixed:
            return nil
        case let .fill(min, max):
            return .init(mode: .fill, min: points(min), max: points(max))
        case let .hug(min, max), let .unknown(min, max):
            return .init(mode: .hug, min: points(min), max: points(max))
        case let .flexible(min, max):
            return .init(mode: .flexible, min: points(min), max: points(max))
        }
    }

    func body(content: Content) -> some View {
        let width = self.sizing(
            for: self.box.width,
            screenSize: self.screenSize.width,
            safeAreaStart: self.safeArea.leading,
            safeAreaEnd: self.safeArea.trailing
        )
        let height = self.sizing(
            for: self.box.height,
            screenSize: self.screenSize.height,
            safeAreaStart: self.safeArea.top,
            safeAreaEnd: self.safeArea.bottom
        )

        self.framed(content, width, height)
            .declaringProposal(.horizontal, unspecified: self.unspecifiedProposal(self.box.width, width))
            .declaringProposal(.vertical, unspecified: self.unspecifiedProposal(self.box.height, height))
            .declaringHug(.horizontal, width.flatMap { $0.mode == .flexible ? nil : $0.mode == .hug })
            .declaringHug(.vertical, height.flatMap { $0.mode == .flexible ? nil : $0.mode == .hug })
            .declaringSizedByHug(.horizontal, self.sizedByHug(self.box.width))
            .declaringSizedByHug(.vertical, self.sizedByHug(self.box.height))
    }

    /// See `AdaptyUISizedByHugAxesKey`.
    private func sizedByHug(_ length: VC.Box.Length?) -> Bool? {
        switch length {
        case nil, .flexible: nil
        case .hug, .unknown: true
        case .fill, .fixed: false
        }
    }

    /// A fixed length hands its own down. A `hug` measures its content
    /// with no length on the axis. `fill` clamps the box's proposal and passes no
    /// length on where it has none, so it declares nothing, as an unconstrained
    /// axis does. See `AdaptyUIUnspecifiedProposalAxesKey`.
    private func unspecifiedProposal(
        _ length: VC.Box.Length?,
        _ sizing: AdaptyUIBoxFrameLayout.Sizing?
    ) -> Bool? {
        if case .fixed = length { return false }
        return sizing?.mode == .hug ? true : nil
    }

    /// The axes along which a native stack shares out its length.
    private var nativeStackAxes: Axis.Set {
        var axes: Axis.Set = []
        if self.stackItemAxes.contains(.horizontal) { axes.insert(.horizontal) }
        if self.stackItemAxes.contains(.vertical) { axes.insert(.vertical) }
        return axes
    }

    @ViewBuilder
    private func framed(
        _ content: Content,
        _ width: AdaptyUIBoxFrameLayout.Sizing?,
        _ height: AdaptyUIBoxFrameLayout.Sizing?
    ) -> some View {
        if width == nil, height == nil {
            content
        } else {
            AdaptyUIBoxFrameLayout(
                width: width,
                height: height,
                alignment: UnitPoint(
                    x: self.box.horizontalAlignment.anchorFraction(with: self.layoutDirection),
                    y: self.box.verticalAlignment.anchorFraction
                ),
                growsWithContent: self.nativeStackAxes,
                contentAtZero: self.stackItemAxes.flexAxes,
                cellAxes: self.stackItemAxes.cellAxes,
                flexAxis: self.stackItemAxes.isDisjoint(with: .cell) ? nil : self.flexAxis,
                yielding: self.stretchAxes
            ) {
                content
            }
        }
    }
}

extension View {
    @available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
    func rangedFrame(
        box: VC.Box,
        stackItemAxes: AdaptyUIStackItemAxes = [],
        stretchAxes: Axis.Set = []
    ) -> some View {
        modifier(AdaptyUIRangedFrameModifier(box: box, stackItemAxes: stackItemAxes, stretchAxes: stretchAxes))
    }
}

#endif
