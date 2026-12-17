//
//  AdaptyUIStackView.swift
//
//
//  Created by Aleksey Goncharov on 2.4.24..
//

#if canImport(UIKit)

import SwiftUI

@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIStackView<ScreenHolderContent: View>: View {
    @Environment(\.layoutDirection)
    private var layoutDirection: LayoutDirection
    @Environment(\.adaptySizedByHugAxes)
    private var sizedByHugAxes: Axis.Set
    @Environment(\.adaptyElementPool)
    private var elementPool: [VC.Element]

    private let stack: VC.Stack
    private let screenHolderBuilder: () -> ScreenHolderContent

    init(
        _ stack: VC.Stack,
        @ViewBuilder screenHolderBuilder: @escaping () -> ScreenHolderContent
    ) {
        self.stack = stack
        self.screenHolderBuilder = screenHolderBuilder
    }

    var body: some View {
        let stretch = stretch
        if stretch.placed.isEmpty {
            nativeStack(stretch.yielding)
        } else {
            AdaptyUICrossAxisLayout(axes: stretch.placed) {
                nativeStack(stretch.yielding)
            }
        }
    }

    @ViewBuilder
    private func nativeStack(_ stretchAxes: Axis.Set) -> some View {
        switch stack.type {
        case .vertical:
            VStack(alignment: stack.horizontalAlignment.swiftuiValue(with: layoutDirection),
                   spacing: stack.spacing)
            {
                stackItems(stretchAxes)
            }
        case .horizontal:
            HStack(alignment: stack.verticalAlignment.swiftuiValue, spacing: stack.spacing) {
                stackItems(stretchAxes)
            }
        case .z:
            ZStack(
                alignment: .from(
                    horizontal: stack.horizontalAlignment.swiftuiValue(with: layoutDirection),
                    vertical: stack.verticalAlignment.swiftuiValue
                )
            ) {
                stackItems(stretchAxes)
            }
        }
    }

    private func stackItems(_ stretchAxes: Axis.Set) -> some View {
        ForEach(0 ..< stack.items.count, id: \.self) { idx in
            switch stack.items[idx] {
            case let .space(count):
                if count > 0 {
                    ForEach(0 ..< count, id: \.self) { _ in
                        Spacer()
                    }
                }
            case let .element(element):
                AdaptyUIElementView(
                    element,
                    stretchAxes: stretchAxes.intersection(fillAxes(of: element)),
                    screenHolderBuilder: screenHolderBuilder
                )
            }
        }
    }

    /// The axes across the stack on which its `fill` items take the length the
    /// stack sets there, as a `fill` child of a `hug` container does in CSS
    /// (`align-self: stretch`) and in Figma (fill container in a hug auto-layout).
    /// On such an axis the nearest `box` above with a length is a `hug` one, so
    /// the stack has no length there but the one its items set, and at least one
    /// item is a `fill` box there.
    /// - `placed`: the stack is placed with its own length on these axes, so its
    ///   `fill` items take the length of the longest item.
    /// - `yielding`: the axes of `placed` where another item, not a `fill` box
    ///   there, sets the length: the `fill` items add nothing to it.
    private var stretch: (placed: Axis.Set, yielding: Axis.Set) {
        let across: Axis.Set = switch stack.type {
        case .vertical: .horizontal
        case .horizontal: .vertical
        case .z: [.horizontal, .vertical]
        }
        var placed: Axis.Set = []
        var yielding: Axis.Set = []
        for axis in [Axis.Set.horizontal, .vertical]
            where across.contains(axis) && sizedByHugAxes.contains(axis)
        {
            var fills = false
            var others = false
            for item in stack.items {
                guard case let .element(index) = item else { continue }
                if fillAxes(of: index).contains(axis) { fills = true } else { others = true }
            }
            if fills { placed.insert(axis) }
            if fills, others { yielding.insert(axis) }
        }
        return (placed, yielding)
    }

    private func fillAxes(of index: VC.ElementIndex) -> Axis.Set {
        guard case let .box(box, _) = elementPool[safe: index] else { return [] }
        var axes: Axis.Set = []
        if case .fill = box.width { axes.insert(.horizontal) }
        if case .fill = box.height { axes.insert(.vertical) }
        return axes
    }
}

#endif
