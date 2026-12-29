//
//  FillMaxStackTests.swift
//  AdaptyTests
//

@testable import AdaptyUIBuilder
import SwiftUI
import Testing
#if canImport(UIKit)
import UIKit

/// Renders element trees through `AdaptyUIElementView` and checks where the
/// content of `fill_max` boxes lands.
///
/// A `fill_max` box is the length its parent proposes, and content that is longer
/// overflows by the box's alignment. An item of a `v_stack`, `h_stack` or
/// `flex_stack` is the exception along the stack: there the box is never shorter
/// than its content, so the stack shares its length out by what the items need.
@Suite(
    "AdaptyUIBuilder Tests",
    .component("AdaptyUIBuilder"),
    .epic("Box Layout"),
    .feature("fill_max in a stack"),
    .risk(.critical),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic)
)
@MainActor
struct FillMaxStackTests {
    /// Where the root element and the leaves ended up, a leaf by its size.
    final class Frames {
        /// The side of the window the root is laid out in.
        static let side: CGFloat = 600

        var root: CGSize?
        var leaves: [String: CGRect] = [:]
        /// Leaves record their frames in the window. In right-to-left the root
        /// starts at the right edge of the window, and `leaf` counts `x` from it.
        var rightToLeft = false

        func leaf(_ width: Double, _ height: Double) -> CGRect? {
            guard var frame = leaves[Self.key(CGSize(width: width, height: height))] else { return nil }
            if rightToLeft { frame.origin.x = Self.side - frame.maxX }
            return frame
        }

        static func key(_ size: CGSize) -> String { "\(size.width)x\(size.height)" }
    }

    /// Proposes its child exactly `proposal`, places it at the origin and records
    /// the size the child answers.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    struct Root: Layout {
        let proposal: ProposedViewSize
        let frames: Frames

        func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
            proposal.replacingUnspecifiedDimensions()
        }

        func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
            guard let element = subviews.first else { return }
            frames.root = element.sizeThatFits(proposal)
            element.place(at: bounds.origin, proposal: proposal)
        }
    }

    /// The content of a leaf: takes the proposal for its size and records where it
    /// was placed. Every leaf sits in a box of a fixed size of its own, which is
    /// what tells the leaves apart.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    struct Leaf: Layout {
        let frames: Frames

        func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
            proposal.replacingUnspecifiedDimensions(by: .zero)
        }

        func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout ()) {
            frames.leaves[Frames.key(bounds.size)] = bounds
        }
    }

    /// An element pool under construction.
    struct Tree {
        var pool: [VC.Element] = []

        mutating func add(_ element: VC.Element) -> VC.ElementIndex {
            pool.append(element)
            return pool.count - 1
        }

        mutating func leaf(_ width: Double, _ height: Double) -> VC.ElementIndex {
            let holder = add(.screenHolder)
            return box(width: .fixed(.point(width)), height: .fixed(.point(height)), holder)
        }

        /// A box of a fixed size that records nothing: a button draws its content
        /// without the leaves, and a box with no view in it would have no size.
        mutating func block(_ width: Double, _ height: Double) -> VC.ElementIndex {
            let spacer = add(.stack(.init(
                type: .vertical,
                horizontalAlignment: .center,
                verticalAlignment: .center,
                spacing: 0,
                items: [.space(1)]
            ), nil))
            return box(width: .fixed(.point(width)), height: .fixed(.point(height)), spacer)
        }

        mutating func box(
            width: VC.Box.Length? = nil,
            height: VC.Box.Length? = nil,
            h: VC.HorizontalAlignment = .center,
            v: VC.VerticalAlignment = .center,
            _ content: VC.ElementIndex
        ) -> VC.ElementIndex {
            add(.box(.init(width: width, height: height, horizontalAlignment: h, verticalAlignment: v, content: content), nil))
        }

        /// A box that is `fill_max` on both axes.
        mutating func fill(
            h: VC.HorizontalAlignment = .center,
            v: VC.VerticalAlignment = .center,
            _ content: VC.ElementIndex
        ) -> VC.ElementIndex {
            box(width: .fill(min: nil, max: nil), height: .fill(min: nil, max: nil), h: h, v: v, content)
        }

        mutating func stack(_ type: VC.Stack.Kind, _ items: [VC.ElementIndex]) -> VC.ElementIndex {
            add(.stack(.init(
                type: type,
                horizontalAlignment: .center,
                verticalAlignment: .center,
                spacing: 0,
                items: items.map { .element($0) }
            ), nil))
        }

        mutating func flexStack(_ direction: VC.Flex.Direction, _ items: [VC.ElementIndex]) -> VC.ElementIndex {
            add(.flexStack(.init(
                condition: [],
                direction: direction,
                horizontalAlignment: .center,
                verticalAlignment: .center,
                horizontalSpacing: 0,
                verticalSpacing: 0,
                items: items.map { .element($0) },
                transition: nil
            ), nil))
        }

        mutating func button(_ content: VC.ElementIndex) -> VC.ElementIndex {
            add(.button(.init(actions: [], content: content, legacySelectedContent: nil, legacyIsSelected: nil), nil))
        }

        mutating func switchTo(_ content: VC.ElementIndex) -> VC.ElementIndex {
            add(.switch(.init(cases: [], default: content, transition: nil), nil))
        }
    }

    /// Lays `view` out in a window at the origin, with `pool` for its elements.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    static func host(_ view: some View, pool: [VC.Element], layoutDirection: LayoutDirection = .leftToRight) -> UIWindow {
        let root = view
            .environment(\.adaptyElementPool, pool)
            .environmentObject(AdaptyUIEventBus())
            .environment(\.layoutDirection, layoutDirection)
            // Without the safe area the root sits at the origin of the window on every
            // device: unequal top and bottom insets would move it by half their difference.
            .frame(width: Frames.side, height: Frames.side, alignment: .topLeading)
            .ignoresSafeArea()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: Frames.side, height: Frames.side))
        window.rootViewController = UIHostingController(rootView: root)
        window.makeKeyAndVisible()
        window.rootViewController?.view.layoutIfNeeded()
        return window
    }

    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    static func render(
        _ tree: Tree,
        _ root: VC.ElementIndex,
        width: CGFloat?,
        height: CGFloat?,
        layoutDirection: LayoutDirection = .leftToRight,
        in slot: (AnyView) -> AnyView = { $0 }
    ) -> Frames {
        let frames = Frames()
        frames.rightToLeft = layoutDirection == .rightToLeft
        let element = AdaptyUIElementView(root, screenHolderBuilder: { Leaf(frames: frames) { Color.clear } })
        let window = host(
            Root(proposal: ProposedViewSize(width: width, height: height), frames: frames) { slot(AnyView(element)) },
            pool: tree.pool,
            layoutDirection: layoutDirection
        )
        window.isHidden = true
        return frames
    }

    // MARK: - Native stacks

    /// What an item of a stack was asked along the stack, and where it was placed.
    final class Probe {
        var asked: [CGFloat?] = []
        var placed: CGRect?
    }

    /// An item that answers `answer(proposal)` along `axis`.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    struct Scripted: Layout {
        let axis: Axis
        let probe: Probe
        let answer: @Sendable (CGFloat?) -> CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
            let proposed = axis == .vertical ? proposal.height : proposal.width
            probe.asked.append(proposed)
            return axis == .vertical
                ? CGSize(width: proposal.width ?? 10, height: answer(proposed))
                : CGSize(width: answer(proposed), height: proposal.height ?? 10)
        }

        func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout ()) {
            probe.placed = bounds
        }
    }

    /// What the rule for stacks rests on. A `VStack` or an `HStack` asks each item
    /// for its length at zero and at infinity, then offers the items equal shares
    /// of what is left and takes an item's answer for the length it used. It
    /// offers no item more for a minimum above the share: an item that answers
    /// the offer itself gets the share, also where it answers zero with its
    /// content, and only an item that answers a lesser offer with its content
    /// gets what the content needs. So along a native stack the box itself has to
    /// grow; `flex_stack` has a solver of its own, which can do it for the box.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test("A native stack takes what an item answers to its share", arguments: [Axis.vertical, .horizontal])
    func nativeStackModel(axis: Axis) {
        /// Items with content of 30 and 50 in a stack of 80.
        func items(_ answer: @escaping @Sendable (_ proposed: CGFloat?, _ content: CGFloat) -> CGFloat) -> [Probe] {
            let probes = [Probe(), Probe()]
            let first = Scripted(axis: axis, probe: probes[0], answer: { answer($0, 30) }) { Color.clear }
            let second = Scripted(axis: axis, probe: probes[1], answer: { answer($0, 50) }) { Color.clear }
            let vertical = axis == .vertical
            let stack = vertical
                ? AnyView(VStack(spacing: 0) { first; second })
                : AnyView(HStack(spacing: 0) { first; second })
            let proposal = ProposedViewSize(width: vertical ? 100 : 80, height: vertical ? 80 : 100)
            Self.host(Root(proposal: proposal, frames: Frames()) { stack }, pool: []).isHidden = true
            return probes
        }
        func lengths(_ probes: [Probe]) -> [CGFloat?] {
            probes.map { axis == .vertical ? $0.placed?.height : $0.placed?.width }
        }

        // A box that takes the offer, and answers zero with its content.
        let offered = items { proposed, content in proposed.map { $0 == 0 ? content : $0 } ?? content }
        #expect(lengths(offered) == [40, 40])
        #expect(offered.allSatisfy { $0.asked.contains(0) && $0.asked.contains(CGFloat.infinity) })

        // A box that is never shorter than its content.
        let grown = items { proposed, content in proposed.map { max($0, content) } ?? content }
        #expect(lengths(grown) == [30, 50])
    }

    // MARK: - Stacks

    enum StackKind: String, CaseIterable, CustomStringConvertible {
        case vStack, hStack, flexStackColumn, flexStackRow, columnAsStack, rowAsStack

        var description: String { rawValue }

        var vertical: Bool {
            switch self {
            case .vStack, .flexStackColumn, .columnAsStack: true
            case .hStack, .flexStackRow, .rowAsStack: false
            }
        }

        func build(_ tree: inout Tree, _ items: [VC.ElementIndex]) -> VC.ElementIndex {
            let params = VC.StackParams(horizontalAlignment: .center, verticalAlignment: .center)
            let cells = items.map {
                VC.GridItem(length: .weight(1), horizontalAlignment: .center, verticalAlignment: .center, content: $0)
            }
            switch self {
            case .vStack: return tree.stack(.vertical, items)
            case .hStack: return tree.stack(.horizontal, items)
            case .flexStackColumn: return tree.flexStack(.vertical, items)
            case .flexStackRow: return tree.flexStack(.horizontal, items)
            case .columnAsStack: return tree.add(.column(.init(drawAsStack: params, height: .fill, spacing: 0, items: cells), nil))
            case .rowAsStack: return tree.add(.row(.init(drawAsStack: params, width: .fill, spacing: 0, items: cells), nil))
            }
        }
    }

    /// What wraps a `fill_max` box that is an item of a stack. A button is not
    /// here: it draws no leaf, see `stackSharesByContentOfButtons`.
    enum Wrapper: String, CaseIterable, CustomStringConvertible {
        case none, boxWithoutLengths, switchDefault, zStack, crossStack, fillMaxBox

        var description: String { rawValue }

        func wrap(_ tree: inout Tree, _ content: VC.ElementIndex, vertical: Bool) -> VC.ElementIndex {
            switch self {
            case .none: content
            case .boxWithoutLengths: tree.box(content)
            case .switchDefault: tree.switchTo(content)
            case .zStack: tree.stack(.z, [content])
            // A row in a column, a column in a row.
            case .crossStack: tree.stack(vertical ? .horizontal : .vertical, [content])
            case .fillMaxBox: tree.fill(content)
            }
        }
    }

    /// Two `fill_max` items with content of 30 and 50 along the stack, in a stack
    /// of `length`: where the content of each starts, and the length of the stack.
    /// `end` aligns the content to the far edge of its box, which pins the far
    /// edge of each box as the near alignment pins the near one.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    static func stackOrigins(
        _ kind: StackKind,
        wrapper: Wrapper = .none,
        length: CGFloat?,
        end: Bool,
        layoutDirection: LayoutDirection = .leftToRight
    ) -> [CGFloat?] {
        var tree = Tree()
        let vertical = kind.vertical
        var items: [VC.ElementIndex] = []
        for content in [30.0, 50.0] {
            let leaf = vertical ? tree.leaf(10, content) : tree.leaf(content, 10)
            let box = tree.fill(h: end ? .trailing : .leading, v: end ? .bottom : .top, leaf)
            items.append(wrapper.wrap(&tree, box, vertical: vertical))
        }
        let root = kind.build(&tree, items)
        let frames = render(
            tree,
            root,
            width: vertical ? 300 : length,
            height: vertical ? length : 300,
            layoutDirection: layoutDirection
        )
        let first = vertical ? frames.leaf(10, 30) : frames.leaf(30, 10)
        let second = vertical ? frames.leaf(10, 50) : frames.leaf(50, 10)
        return [
            vertical ? first?.minY : first?.minX,
            vertical ? second?.minY : second?.minX,
            vertical ? frames.root?.height : frames.root?.width,
        ]
    }

    /// A stack gives each `fill_max` item what its content needs before it shares
    /// the rest: 30 and 50 in 80, halves in 110, and the two minimums where 60 is
    /// not enough for them or no length is proposed.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test(
        "A stack shares its length by the content of fill_max items",
        arguments: StackKind.allCases, [LayoutDirection.leftToRight, .rightToLeft]
    )
    func stackSharesByContent(kind: StackKind, layoutDirection: LayoutDirection) {
        func origins(_ length: CGFloat?, end: Bool) -> [CGFloat?] {
            Self.stackOrigins(kind, length: length, end: end, layoutDirection: layoutDirection)
        }
        #expect(origins(80, end: false) == [0, 30, 80], "80, near edges")
        #expect(origins(80, end: true) == [0, 30, 80], "80, far edges")
        #expect(origins(110, end: false) == [0, 55, 110], "110, near edges")
        #expect(origins(110, end: true) == [25, 60, 110], "110, far edges")
        #expect(origins(60, end: false) == [0, 30, 80], "60, near edges")
        #expect(origins(60, end: true) == [0, 30, 80], "60, far edges")
        #expect(origins(nil, end: false) == [0, 30, 80], "no length, near edges")
        #expect(origins(nil, end: true) == [0, 30, 80], "no length, far edges")
    }

    /// The same through elements that pass the stack's proposal on to the box.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test(
        "A stack shares its length by the content of wrapped fill_max items",
        arguments: [StackKind.vStack, .hStack, .flexStackColumn, .flexStackRow], Wrapper.allCases
    )
    func stackSharesByWrappedContent(kind: StackKind, wrapper: Wrapper) {
        func origins(_ length: CGFloat?, end: Bool) -> [CGFloat?] {
            Self.stackOrigins(kind, wrapper: wrapper, length: length, end: end)
        }
        #expect(origins(80, end: false) == [0, 30, 80], "80, near edges")
        #expect(origins(80, end: true) == [0, 30, 80], "80, far edges")
        #expect(origins(110, end: false) == [0, 55, 110], "110, near edges")
        #expect(origins(110, end: true) == [25, 60, 110], "110, far edges")
        #expect(origins(60, end: false) == [0, 30, 80], "60, near edges")
    }

    /// A button draws its content without the leaves, so the lengths of two
    /// buttons with `fill_max` content of 30 and 50 are read off a marker after
    /// each: 7 and 5 long, at 30 and 87 where the buttons are 30 and 50.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test(
        "A stack shares its length by the content of fill_max items in buttons",
        arguments: [StackKind.vStack, .hStack, .flexStackColumn, .flexStackRow]
    )
    func stackSharesByContentOfButtons(kind: StackKind) {
        func markers(_ length: CGFloat) -> [CGFloat?] {
            var tree = Tree()
            let vertical = kind.vertical
            var items: [VC.ElementIndex] = []
            for (content, marker) in [(30.0, 7.0), (50.0, 5.0)] {
                let box = tree.fill(vertical ? tree.block(10, content) : tree.block(content, 10))
                items.append(tree.button(box))
                items.append(vertical ? tree.leaf(10, marker) : tree.leaf(marker, 10))
            }
            let root = kind.build(&tree, items)
            let frames = Self.render(tree, root, width: vertical ? 300 : length, height: vertical ? length : 300)
            return vertical
                ? [frames.leaf(10, 7)?.minY, frames.leaf(10, 5)?.minY, frames.root?.height]
                : [frames.leaf(7, 10)?.minX, frames.leaf(5, 10)?.minX, frames.root?.width]
        }
        #expect(markers(92) == [30, 87, 92])
        #expect(markers(122) == [55, 117, 122])
        #expect(markers(72) == [30, 87, 92])
    }

    /// Across a stack an item is in a slot: the stack proposes its own length
    /// there, and a `fill_max` item keeps it.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test(
        "A stack keeps a fill_max item at its length across",
        arguments: [StackKind.vStack, .hStack, .flexStackColumn, .flexStackRow]
    )
    func stackKeepsTheLengthAcross(kind: StackKind) throws {
        func origin(end: Bool) -> CGFloat? {
            var tree = Tree()
            let vertical = kind.vertical
            let leaf = vertical ? tree.leaf(180, 10) : tree.leaf(10, 180)
            let box = tree.fill(h: end ? .trailing : .leading, v: end ? .bottom : .top, leaf)
            let root = kind.build(&tree, [box])
            let frames = Self.render(tree, root, width: vertical ? 100 : 300, height: vertical ? 300 : 100)
            return vertical ? frames.leaf(180, 10)?.minX : frames.leaf(10, 180)?.minY
        }
        #expect(try #require(origin(end: false)) == 0)
        #expect(try #require(origin(end: true)) == -80)
    }

    /// The other side of the rule: a stack whose items need more than its slot
    /// gives is longer than the slot, and it is the slot that aligns the stack,
    /// as it aligns any content longer than itself. The alignment of the
    /// `fill_max` item, the top here, has nothing left to align.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test(
        "A stack with fill_max content longer than its slot overflows as a whole",
        arguments: [(VC.VerticalAlignment.top, CGFloat(0)), (.center, -40), (.bottom, -80)]
    )
    func stackOverflowsAsAWhole(slotAlignment: VC.VerticalAlignment, y: CGFloat) throws {
        var tree = Tree()
        let leaf = tree.leaf(10, 180)
        let stack = tree.stack(.vertical, [tree.fill(v: .top, leaf)])
        let root = tree.box(width: .fixed(.point(300)), height: .fixed(.point(100)), v: slotAlignment, stack)
        let frames = Self.render(tree, root, width: 300, height: 400)
        #expect(try #require(frames.leaf(10, 180)).minY == y)
    }

    /// Zero is how a stack asks an item for its minimum. Only along a stack does a
    /// `fill_max` box answer it with its content; anywhere else a box that is
    /// proposed no length at all has none.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test("A fill_max box answers a zero proposal with its content only in a stack")
    func zeroProposal() {
        func height(_ wrap: (inout Tree, VC.ElementIndex) -> VC.ElementIndex) -> CGFloat? {
            var tree = Tree()
            let box = tree.fill(tree.leaf(10, 180))
            let root = wrap(&tree, box)
            return Self.render(tree, root, width: 300, height: 0).root?.height
        }
        #expect(height { _, box in box } == 0)
        #expect(height { tree, box in tree.stack(.z, [box]) } == 0)
        #expect(height { tree, box in tree.stack(.horizontal, [box]) } == 0)
        #expect(height { tree, box in tree.box(height: .fill(min: nil, max: .point(400)), box) } == 0)
        #expect(height { tree, box in tree.stack(.vertical, [box]) } == 180)
        #expect(height { tree, box in tree.flexStack(.vertical, [box]) } == 180)
        // The direction of a `flex_stack` is not known to its items, so they
        // answer the same across it.
        #expect(height { tree, box in tree.flexStack(.horizontal, [box]) } == 180)
    }

    // MARK: - Slots

    /// What stands between a slot of 100 and the `fill_max` box in it.
    enum Path: String, CaseIterable, CustomStringConvertible {
        case direct, boxWithoutLengths, switchDefault, zStack, fillMaxCenter

        var description: String { rawValue }

        func wrap(_ tree: inout Tree, _ content: VC.ElementIndex) -> VC.ElementIndex {
            switch self {
            case .direct: content
            case .boxWithoutLengths: tree.box(content)
            case .switchDefault: tree.switchTo(content)
            case .zStack: tree.stack(.z, [content])
            case .fillMaxCenter: tree.fill(content)
            }
        }
    }

    /// The parent that gives the box a length of 100 and places it as a whole.
    enum Slot: String, CaseIterable, CustomStringConvertible {
        case fixedBox, boundedBox, deckItem, columnCell, pagerPage, vStackItem, hStackItem, flexStackItem

        var description: String { rawValue }
    }

    /// The top of content 180 long in a `fill_max` box with `alignment`, in a slot
    /// of 100 at the top of the root.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    static func overflowOrigin(_ slot: Slot, _ path: Path, alignment: VC.VerticalAlignment) -> CGFloat? {
        var tree = Tree()
        let leaf = tree.leaf(10, 180)
        let box = tree.fill(v: alignment, leaf)
        let content = path.wrap(&tree, box)
        let root: VC.ElementIndex
        var wrapped: (AnyView) -> AnyView = { $0 }
        switch slot {
        case .fixedBox:
            root = tree.box(width: .fixed(.point(300)), height: .fixed(.point(100)), content)
        case .boundedBox:
            root = tree.box(width: .fixed(.point(300)), height: .fill(min: nil, max: .point(100)), content)
        case .deckItem:
            root = tree.add(.deck(.init(width: .fill, height: .fill, items: [.init(
                width: .fixed(.point(300)),
                height: .fixed(.point(100)),
                anchor: .init(x: 0, y: 0),
                position: .init(x: 0, y: 0),
                mirrorInRTL: false,
                content: content
            )]), nil))
        case .columnCell:
            root = tree.add(.column(.init(drawAsStack: nil, height: .hug, spacing: 0, items: [
                .init(length: .fixed(.point(100)), horizontalAlignment: .center, verticalAlignment: .center, content: content),
            ]), nil))
        case .pagerPage:
            root = content
            wrapped = { page in AnyView(AdaptyUIPagerPageSlot(exact: true) { page }.frame(width: 300, height: 100)) }
        // A slot inside a stack: the item of the stack is a box of a fixed length,
        // and what the box holds is no item of the stack.
        case .vStackItem:
            let item = tree.box(width: .fixed(.point(300)), height: .fixed(.point(100)), content)
            root = tree.stack(.vertical, [item])
        case .hStackItem:
            let item = tree.box(width: .fixed(.point(300)), height: .fixed(.point(100)), content)
            root = tree.stack(.horizontal, [item])
        case .flexStackItem:
            let item = tree.box(width: .fixed(.point(300)), height: .fixed(.point(100)), content)
            root = tree.flexStack(.vertical, [item])
        }
        return render(tree, root, width: 300, height: 400, in: wrapped).leaf(10, 180)?.minY
    }

    /// A slot keeps the box at its length whatever stands between them, and the
    /// overflow follows the alignment of the box: the top stays at the top, the
    /// bottom at the bottom.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test("A slot keeps a fill_max box at its length", arguments: Slot.allCases, Path.allCases)
    func slotKeepsTheLength(slot: Slot, path: Path) {
        let origins = [VC.VerticalAlignment.top, .center, .bottom].map {
            Self.overflowOrigin(slot, path, alignment: $0)
        }
        #expect(origins == [0, -40, -80])
    }

    /// Along the row the same holds in both directions, `x` counted from the
    /// leading edge.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test(
        "A slot keeps a fill_max box at its length across in both directions",
        arguments: [
            (VC.HorizontalAlignment.leading, LayoutDirection.leftToRight, CGFloat(0)),
            (.trailing, .leftToRight, -80),
            (.left, .leftToRight, 0),
            (.right, .leftToRight, -80),
            (.leading, .rightToLeft, 0),
            (.trailing, .rightToLeft, -80),
            (.left, .rightToLeft, -80),
            (.right, .rightToLeft, 0),
        ]
    )
    func slotKeepsTheLengthAcross(alignment: VC.HorizontalAlignment, layoutDirection: LayoutDirection, x: CGFloat) throws {
        var tree = Tree()
        let leaf = tree.leaf(180, 10)
        let fill = tree.fill(h: alignment, leaf)
        let slot = tree.box(width: .fixed(.point(100)), height: .fixed(.point(40)), tree.box(fill))
        let root = tree.stack(.horizontal, [slot])
        let frames = Self.render(tree, root, width: 300, height: 100, layoutDirection: layoutDirection)
        #expect(try #require(frames.leaf(180, 10)).minX == x)
    }

    // MARK: - Animated length

    final class Play: ObservableObject {
        @Published var animations: [VC.Animation] = []
    }

    /// The element as `AdaptyUIElementView` renders it for an item of a `v_stack`,
    /// with the animations to play in the test's hands.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    struct Animated: View {
        @ObservedObject var play: Play
        let element: VC.Element
        let frames: Frames

        var body: some View {
            AdaptyUIElementWithoutPropertiesView(
                element,
                index: 0,
                stackItemAxes: .vertical,
                playAnimations: $play.animations,
                screenHolderBuilder: { Leaf(frames: frames) { Color.clear } }
            )
        }
    }

    enum AnimatedBox: String, CaseIterable, CustomStringConvertible {
        case withoutHeight, fillMax, upTo200

        var description: String { rawValue }

        var height: VC.Box.Length? {
            switch self {
            case .withoutHeight: nil
            case .fillMax: .fill(min: nil, max: nil)
            case .upTo200: .fill(min: nil, max: .point(200))
            }
        }
    }

    /// A box whose height animates holds its content in a frame of that height,
    /// aligned by the box. Inside it a `fill_max` box is in a slot, also where the
    /// animated box is an item of a stack: content of 100 aligned to the bottom
    /// starts at 60 in a height of 160 and at -40 in a height of 60.
    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test(
        "A box of an animated length is a slot for its content",
        arguments: AnimatedBox.allCases, [(CGFloat(160), CGFloat(60)), (60, -40)]
    )
    func animatedLengthIsASlot(box: AnimatedBox, animation: (height: CGFloat, y: CGFloat)) async throws {
        var tree = Tree()
        let leaf = tree.leaf(10, 100)
        let fill = tree.fill(v: .bottom, leaf)
        let outer = tree.box(width: .fixed(.point(300)), height: box.height, v: .top, fill)

        let frames = Frames()
        let play = Play()
        let window = Self.host(
            Root(proposal: ProposedViewSize(width: 300, height: 200), frames: frames) {
                VStack(spacing: 0) { Animated(play: play, element: tree.pool[outer], frames: frames) }
            },
            pool: tree.pool
        )
        defer { window.isHidden = true }
        // Before the animation the content fills the 200 of the stack.
        #expect(try #require(frames.leaf(10, 100)).minY == 100)

        let height = VC.Unit.point(Double(animation.height))
        play.animations = [.init(
            timeline: .init(duration: 0.01, interpolator: .linear, startDelay: 0, loopMode: nil, loopDelay: 0, pingPongDelay: 0, rawLoopCount: 1),
            kind: .box(.init(width: nil, height: .init(start: height, end: height)))
        )]
        try await Task.sleep(nanoseconds: 300_000_000)
        window.rootViewController?.view.setNeedsLayout()
        window.rootViewController?.view.layoutIfNeeded()
        #expect(try #require(frames.leaf(10, 100)).minY == animation.y)
    }
}
#endif

/// The arithmetic of `flex_stack` with items that answer an offer with the offer
/// itself, as a `fill_max` box does, and a zero offer with the length of their
/// content.
@Suite(
    "AdaptyUIBuilder Tests",
    .component("AdaptyUIBuilder"),
    .epic("Box Layout"),
    .feature("fill_max in a stack"),
    .risk(.critical),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic)
)
struct FillMaxFlexStackSolverTests {
    static func solve(_ contents: [CGFloat], in length: CGFloat?) -> AdaptyUIFlexStackSolver.Result {
        AdaptyUIFlexStackSolver.solve(
            axis: .vertical,
            spacing: 0,
            crossAnchor: 0,
            children: contents.map { _ in .init(isSpace: false, priority: 0) },
            proposedWidth: 300,
            proposedHeight: length,
            measure: { index, width, height in
                let content = contents[index]
                return CGSize(width: width ?? 10, height: height.map { $0 == 0 ? content : $0 } ?? content)
            }
        )
    }

    static func lengths(_ contents: [CGFloat], in length: CGFloat?) -> [CGFloat] {
        solve(contents, in: length).frames.map(\.size.height)
    }

    @Test("flex_stack gives an item its minimum where the share is less")
    func minimumOverShare() {
        #expect(Self.lengths([30, 50], in: 80) == [30, 50])
        #expect(Self.lengths([50, 30], in: 80) == [50, 30])
        #expect(Self.lengths([30, 50], in: 110) == [55, 55])
        #expect(Self.lengths([30, 50], in: 60) == [30, 50])
        #expect(Self.solve([30, 50], in: 60).size.height == 80)
        #expect(Self.lengths([30, 50], in: nil) == [30, 50])
    }

    /// The item is placed with the length it was sized with, not with the share.
    @Test("flex_stack places an item with its minimum")
    func placesWithTheMinimum() {
        #expect(Self.solve([30, 50], in: 80).frames.map(\.offerHeight) == [30, 50])
        #expect(Self.solve([30, 50], in: 110).frames.map(\.offerHeight) == [55, 55])
    }
}
