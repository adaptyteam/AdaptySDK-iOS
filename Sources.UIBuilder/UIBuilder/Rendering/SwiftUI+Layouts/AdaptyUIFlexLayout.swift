//
//  AdaptyUIFlexLayout.swift
//  AdaptyUIBuilder
//

import SwiftUI

/// The axis a `flex` lays its items out along, written by `AdaptyUIFlexLayout`
/// once it picks it and read by the boxes in its cells in the same layout pass:
/// the cell sets an item's length only along that axis.
final class AdaptyUIFlexAxis: @unchecked Sendable {
    var axis: Axis?
}

struct AdaptyUIFlexAxisKey: EnvironmentKey {
    static let defaultValue: AdaptyUIFlexAxis? = nil
}

extension EnvironmentValues {
    var adaptyFlexAxis: AdaptyUIFlexAxis? {
        get { self[AdaptyUIFlexAxisKey.self] }
        set { self[AdaptyUIFlexAxisKey.self] = newValue }
    }
}

/// Lays out the items of a `Flex` as a row or as a column, chosen from the
/// proposal of the same layout pass.
///
/// `AdaptyUIFlexDirectionSolver` picks the direction and the weighted layout of
/// that direction does the rest, so a flex lays out exactly as the row or the
/// column it turns into. The two take the same subviews, matched to items by
/// `AdaptyUIWeightedItemKey`, and keep their identity when the direction changes.
/// Nothing is cached between calls.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIFlexLayout: Layout {
    let conditions: [VC.Condition]
    let direction: VC.Flex.Direction
    let screenSize: CGSize
    let orientation: VC.Orientation
    /// The axes a box with `shrink` hugs the flex on.
    let huggedAxes: Axis.Set
    /// The axes without a length from above, where the proposal is not read.
    /// See `AdaptyUIUnspecifiedProposalAxesKey`.
    var unspecifiedAxes: Axis.Set = []
    let row: AdaptyUIWeightedLayout
    let column: AdaptyUIWeightedLayout
    /// Receives the axis picked, see `AdaptyUIFlexAxis`.
    var flexAxis: AdaptyUIFlexAxis?

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        layout(for: proposal, subviews: subviews).sizeThatFits(proposal: proposal, subviews: subviews, cache: &cache)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        layout(for: proposal, subviews: subviews).placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &cache)
    }

    /// The default merges the children's guides, which asks every child down the
    /// tree again. Nothing in the rendering aligns to a container's guides.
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

    private func layout(for proposal: ProposedViewSize, subviews: Subviews) -> AdaptyUIWeightedLayout {
        let read = proposal.withoutLength(on: unspecifiedAxes)
        let chosen = AdaptyUIFlexDirectionSolver.direction(
            conditions: conditions,
            direction: direction,
            proposedWidth: read.width,
            proposedHeight: read.height,
            hugsWidth: huggedAxes.contains(.horizontal),
            hugsHeight: huggedAxes.contains(.vertical),
            screen: screenSize,
            orientation: orientation,
            naturalSize: {
                var cache: Void = ()
                // The cells measured here are those of the default direction.
                flexAxis?.axis = direction == .horizontal ? .horizontal : .vertical
                return (direction == .horizontal ? row : column)
                    .sizeThatFits(proposal: proposal, subviews: subviews, cache: &cache)
            }
        )
        flexAxis?.axis = chosen == .horizontal ? .horizontal : .vertical
        return chosen == .horizontal ? row : column
    }
}

@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
extension ProposedViewSize {
    /// The proposal with no length on `axes`.
    func withoutLength(on axes: Axis.Set) -> ProposedViewSize {
        ProposedViewSize(
            width: axes.contains(.horizontal) ? nil : width,
            height: axes.contains(.vertical) ? nil : height
        )
    }
}
