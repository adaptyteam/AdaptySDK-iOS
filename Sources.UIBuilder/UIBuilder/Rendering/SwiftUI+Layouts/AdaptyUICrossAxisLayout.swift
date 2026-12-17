//
//  AdaptyUICrossAxisLayout.swift
//  AdaptyUIBuilder
//

import SwiftUI

/// Places a native stack with its own length across it where it was offered none.
///
/// A native stack proposes each item the stack's proposal across its axis, so with
/// none there a `fill` item that yields (see `AdaptyUIBoxFrameLayout.yielding`)
/// takes nothing. Placed with the length it answered, the stack proposes the
/// length its other items set to all of them, and the `fill` item takes it. Used
/// only on the axes of `AdaptyUIStackView.stretchAxes`.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUICrossAxisLayout: Layout {
    /// The axes across the stack on which it is placed with its own length.
    var axes: Axis.Set

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) -> CGSize {
        subviews.first?.sizeThatFits(proposal) ?? .zero
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        var placed = proposal
        if axes.contains(.horizontal), placed.width == nil { placed.width = bounds.width }
        if axes.contains(.vertical), placed.height == nil { placed.height = bounds.height }
        subviews.first?.place(at: bounds.origin, proposal: placed)
    }
}
