//
//  AdaptyUIBoxFrameLayout.swift
//  AdaptyUIBuilder
//

import SwiftUI

/// The `sizing` / `min` / `max` frame of a box.
///
/// Sizes like SwiftUI's `frame(minWidth:maxWidth:minHeight:maxHeight:alignment:)`,
/// but places the child with the proposal it was measured with. The native frame
/// measures the child again with its own size, and on an axis without bounds its
/// size is the child's answer, so the child got that answer back as a proposal
/// whenever the parent proposed a number on that axis. Content that picks its
/// layout from the proposal then placed a different layout than it was measured
/// with.
///
/// Per axis with a sizing:
/// - the child is proposed the box's proposal clamped to the bounds, `nil` staying
///   `nil`;
/// - `fill` takes the proposal, `hug` the child's own size — its answer to no
///   proposal on that axis, or to the proposal if that is less — but no more
///   than the proposal; a missing proposal counts as the child;
/// - the result is clamped as `max(min, min(max, length))`: when `min` exceeds
///   `max`, `min` wins.
///
/// Content longer than the box sticks out of it along `alignment`: the box does
/// not grow after it and does not clip it. A `hug` box places content no shorter
/// than itself at the content's own height, as `fixedSize` does; along the width it
/// proposes its own, which is what a text wraps at. Two answers are not that rule, both for
/// a box that is an item of a stack, see `AdaptyUIStackItemAxes`: on the
/// axes of `growsWithContent` a `fill` box is never shorter than the child and,
/// along the height, a `hug` box takes the child's own size whatever the
/// proposal; along the width a `hug` box still takes no more than it is offered,
/// so a text in a row wraps instead of pushing its siblings out. On the
/// axes of `contentAtZero` it answers a zero proposal with the child's size.
///
/// Several subviews — a custom element that renders more than one view — each get
/// this frame and overlay each other; the box is the largest of them.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIBoxFrameLayout: Layout {
    /// How a box sizes itself along one axis.
    struct Sizing: Equatable {
        enum Mode: Equatable {
            case fill
            case hug
            /// The child's answer to the clamped proposal, clamped.
            case flexible
        }

        var mode: Mode
        var min: CGFloat?
        var max: CGFloat?
    }

    /// `nil` takes the child's size.
    var width: Sizing?
    var height: Sizing?
    /// Where the child sits in the box: `0` leading/top, `1` trailing/bottom.
    var alignment: UnitPoint
    /// The axes on which a `fill` box is never shorter than the child and, on the
    /// vertical one, a `hug` box takes the child's own size whatever the
    /// proposal. Set where
    /// the box is an item of a `v_stack` or an `h_stack`, see
    /// `AdaptyUIStackItemAxes`.
    var growsWithContent: Axis.Set = []
    /// The axes on which the box answers a zero proposal with the child's
    /// size. Zero is how a stack asks an item for its minimum, and the box cannot
    /// show its content in less. Set where the box is an item of a `flex_stack`,
    /// see `AdaptyUIStackItemAxes`.
    var contentAtZero: Axis.Set = []
    /// The axes on which the box is an item of a `row`, a `column` or a `flex`
    /// whose cell sets its length: a `flexible` box takes the cell there instead
    /// of its content's answer. See `AdaptyUIStackItemAxes`.
    var cellAxes: Axis.Set = []
    /// In a cell of a `flex`, which marks both axes as it picks its axis in the
    /// layout pass: the axis it picked, the only one its cell sets.
    var flexAxis: AdaptyUIFlexAxis?
    /// The axes on which a `fill` box takes the length the stack's other items
    /// set when the stack is placed with it. Offered no length, it answers none
    /// of its own on the height, adding nothing to the stack, and its content's
    /// on the width, so that a `hug` box around the stack is at least as wide as
    /// that content. Set where the stack is sized by a `hug` box across its
    /// axis, see `AdaptyUIStackView`.
    var yielding: Axis.Set = []

    private func inCell(_ axis: Axis) -> Bool {
        guard cellAxes.contains(axis == .horizontal ? .horizontal : .vertical) else { return false }
        guard let picked = flexAxis?.axis else { return true }
        return picked == axis
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) -> CGSize {
        let childProposal = childProposal(proposal)
        return subviews.reduce(CGSize.zero) { size, subview in
            var child = subview.sizeThatFits(childProposal)
            var own = ideal(of: subview, childProposal, child)
            let boxWidth = Self.length(
                proposal.width,
                child: child.width,
                ideal: own.width,
                width,
                grows: growsWithContent.contains(.horizontal),
                hugGrows: false,
                contentAtZero: contentAtZero.contains(.horizontal),
                inCell: inCell(.horizontal),
                yields: yielding.contains(.horizontal),
                yieldsAtContent: true
            )
            // A text that hugs its width wraps at that width, not at the one it was
            // offered: its height is the one at the box's width. So does a text in
            // a `flexible` box whose bounds changed the width it answered.
            if width?.mode == .hug && boxWidth != childProposal.width
                || width?.mode == .flexible && boxWidth != child.width
            {
                let atBoxWidth = ProposedViewSize(width: boxWidth, height: childProposal.height)
                child = subview.sizeThatFits(atBoxWidth)
                own = ideal(of: subview, atBoxWidth, child)
            }
            return CGSize(
                width: max(size.width, boxWidth),
                height: max(size.height, Self.length(
                    proposal.height,
                    child: child.height,
                    ideal: own.height,
                    height,
                    grows: growsWithContent.contains(.vertical),
                    hugGrows: growsWithContent.contains(.vertical),
                    contentAtZero: contentAtZero.contains(.vertical),
                    inCell: inCell(.vertical),
                    yields: yielding.contains(.vertical)
                ))
            )
        }
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        let measured = childProposal(proposal)
        for subview in subviews {
            let child = subview.sizeThatFits(measured)
            var placed = Self.placementProposal(box: bounds.size, child: child, measured: measured)
            // A `hug` box no taller than its content places it as `fixedSize` does,
            // with no height: content laid out at the height it was measured at
            // is not that layout — a stack shares a number among its flexible
            // rows evenly, and a text measured with less height than it needs is
            // cut, not wrapped. Content taller than the box sticks out along
            // `alignment`. Only a `min` above the content proposes a height.
            if height?.mode == .hug,
               bounds.height <= subview.sizeThatFits(ProposedViewSize(width: placed.width, height: nil)).height
            {
                placed.height = nil
            }
            let size = placed == measured ? child : subview.sizeThatFits(placed)
            subview.place(
                at: CGPoint(
                    x: bounds.minX + Self.offset(alignment.x, bounds.width - size.width),
                    y: bounds.minY + Self.offset(alignment.y, bounds.height - size.height)
                ),
                proposal: placed
            )
        }
    }

    /// The default merges the children's guides, which asks every child down the
    /// tree again. Nothing in the rendering aligns to a box's guides.
    func explicitAlignment(
        of _: HorizontalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGFloat? {
        nil
    }

    func explicitAlignment(
        of _: VerticalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGFloat? {
        nil
    }

    /// The child's own size on the `hug` axes: its answer to no proposal on that
    /// axis and the clamped one on the other, so a text still wraps at the width
    /// it is offered when it hugs its height. Content that takes whatever it is
    /// offered, an empty box for one, has no size of its own to hug but the one it
    /// is offered, and a hugging box would take all of it.
    private func ideal(
        of subview: LayoutSubview,
        _ childProposal: ProposedViewSize,
        _ child: CGSize
    ) -> CGSize {
        CGSize(
            width: width?.mode == .hug
                ? subview.sizeThatFits(ProposedViewSize(width: nil, height: childProposal.height)).width
                : child.width,
            height: height?.mode == .hug
                ? subview.sizeThatFits(ProposedViewSize(width: childProposal.width, height: nil)).height
                : child.height
        )
    }

    private func childProposal(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(
            width: proposal.width.map { Self.clamp($0, width) },
            height: proposal.height.map { Self.clamp($0, height) }
        )
    }

    /// Where the child starts in the free space. In an infinite box there is no
    /// place to speak of: the native frame puts the child at infinity or NaN, and a
    /// layout that did the same would crash once mirrored for right-to-left, so the
    /// child stays at the origin.
    private static func offset(_ fraction: CGFloat, _ freeSpace: CGFloat) -> CGFloat {
        let offset = fraction * freeSpace
        return offset.isFinite ? offset : 0
    }

    /// The native frame places the child with its own size, except on an axis
    /// where that size is the child's answer to no proposal at all, which stays
    /// `nil`. Where the box is the child's answer, or the proposal the child was
    /// measured with, on both axes, nothing changes for the child and it keeps the
    /// measured proposal: a number it answered, proposed back, is the echo this
    /// layout exists to avoid. Where the bounds made the box differ from both on
    /// some axis, the child is placed as natively — a `min` stretches content that
    /// takes any offer, and the other axis keeps what the child answered, which
    /// is what holds a wrapped text to the height it was measured with.
    private static func placementProposal(
        box: CGSize,
        child: CGSize,
        measured: ProposedViewSize
    ) -> ProposedViewSize {
        if (box.width == child.width || box.width == measured.width)
            && (box.height == child.height || box.height == measured.height)
        {
            return measured
        }
        return ProposedViewSize(
            width: box.width == child.width && measured.width == nil ? nil : box.width,
            height: box.height == child.height && measured.height == nil ? nil : box.height
        )
    }

    /// The box along one axis. `child` is the child's answer to the clamped
    /// proposal, `ideal` its answer to none on this axis. A `fill` that `yields`
    /// takes the proposal, and answers none with nothing but its `min`, or across
    /// (`yieldsAtContent`) with its content.
    private static func length(
        _ proposed: CGFloat?,
        child: CGFloat,
        ideal: CGFloat,
        _ sizing: Sizing?,
        grows: Bool,
        hugGrows: Bool,
        contentAtZero: Bool,
        inCell: Bool = false,
        yields: Bool,
        yieldsAtContent: Bool = false
    ) -> CGFloat {
        guard let sizing else { return child }
        let length: CGFloat = if contentAtZero, proposed == 0 {
            child
        } else {
            switch sizing.mode {
            case .hug: hugGrows ? ideal : min(ideal, child, proposed ?? child)
            // A `fill` that yields takes exactly what the stack across it sets,
            // even where it is also an item of a stack further up along this axis.
            case .flexible: inCell ? proposed ?? child : child
            // Across, a `fill` measured without a length counts its content: a
            // text next to a narrow item keeps its line instead of wrapping at
            // the item's width.
            case .fill where yields: proposed ?? (yieldsAtContent ? ideal : 0)
            case .fill: grows ? max(child, proposed ?? child) : proposed ?? child
            }
        }
        return clamp(length, sizing)
    }

    /// `max(min, min(max, value))`: when `min` exceeds `max`, `min` wins.
    private static func clamp(_ value: CGFloat, _ sizing: Sizing?) -> CGFloat {
        var result = value
        if let upper = sizing?.max { result = min(result, upper) }
        if let lower = sizing?.min { result = max(result, lower) }
        return result
    }
}
