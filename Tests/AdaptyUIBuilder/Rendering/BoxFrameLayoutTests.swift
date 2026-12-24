//
//  BoxFrameLayoutTests.swift
//  AdaptyTests
//

@testable import AdaptyUIBuilder
import SwiftUI
import Testing
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Checks `AdaptyUIBoxFrameLayout`: the length a box takes for `fill` and `hug`
/// within `min` and `max`, the proposal its child is placed with, and content
/// longer than the box, which sticks out of it.
@Suite(
    "AdaptyUIBuilder Tests",
    .component("AdaptyUIBuilder"),
    .epic("Box Layout"),
    .feature("Box Frame"),
    .risk(.critical),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic)
)
@MainActor
struct BoxFrameLayoutTests {
    typealias Sizing = AdaptyUIBoxFrameLayout.Sizing

    /// Where the box and its child ended up.
    final class Frames {
        var box: CGRect?
        var child: CGRect?
    }

    /// Proposes its child exactly `proposal`, `nil` and infinity included, places
    /// it at the origin with the same proposal and records where it went. It takes
    /// whatever it is offered itself, so an infinite child does not make its own
    /// origin invalid.
    @available(iOS 16.0, *)
    struct Root: Layout {
        let proposal: ProposedViewSize
        let frames: Frames

        func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
            proposal.replacingUnspecifiedDimensions()
        }

        func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
            guard let box = subviews.first else { return }
            frames.box = CGRect(origin: bounds.origin, size: box.sizeThatFits(proposal))
            box.place(at: bounds.origin, proposal: proposal)
        }
    }

    /// Passes everything through to the child and records where it was placed.
    /// A geometry reader would not do: centred on an infinite box it lands at NaN.
    @available(iOS 16.0, *)
    struct ChildProbe: Layout {
        let frames: Frames

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
            subviews.first?.sizeThatFits(proposal) ?? .zero
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
            frames.child = bounds
            // The native frame centres an infinite child in an infinite box at NaN.
            subviews.first?.place(
                at: CGPoint(x: bounds.minX.isNaN ? 0 : bounds.minX, y: bounds.minY.isNaN ? 0 : bounds.minY),
                proposal: proposal
            )
        }
    }

    @available(iOS 16.0, *)
    static func render(_ view: some View) {
        // Without the safe area the root sits at the origin of the window on every
        // device: unequal top and bottom insets would move it by half their difference.
        let root = view.frame(width: 600, height: 600, alignment: .topLeading).ignoresSafeArea()
        #if canImport(UIKit)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 600, height: 600))
        window.rootViewController = UIHostingController(rootView: root)
        window.makeKeyAndVisible()
        window.rootViewController?.view.layoutIfNeeded()
        window.isHidden = true
        #else
        let host = NSHostingView(rootView: root)
        host.frame = CGRect(x: 0, y: 0, width: 600, height: 600)
        host.layoutSubtreeIfNeeded()
        #endif
    }

    /// The width of a box around a child of 100 x 20, proposed `proposed` across.
    @available(iOS 16.0, *)
    @Test(
        "Box frame takes max(min, min(max, length)) of its sizing",
        arguments: [
            // fill takes the proposal, the child without one
            (Sizing(mode: .fill), CGFloat?(300), CGFloat(300)),
            (Sizing(mode: .fill), nil, 100),
            (Sizing(mode: .fill, max: 150), 300, 150),
            (Sizing(mode: .fill, min: 400), 300, 400),
            (Sizing(mode: .fill, min: 200, max: 150), 300, 200),
            (Sizing(mode: .fill), 60, 60),
            // hug takes the child, no more than the proposal
            (Sizing(mode: .hug), 300, 100),
            (Sizing(mode: .hug, max: 80), 300, 80),
            (Sizing(mode: .hug, min: 150), 300, 150),
            (Sizing(mode: .hug, min: 200, max: 150), 300, 200),
            (Sizing(mode: .hug, max: 150), nil, 100),
            (Sizing(mode: .hug), 60, 60),
            // flexible takes the child's answer to the proposal
            (Sizing(mode: .flexible), 300, 100),
            (Sizing(mode: .flexible), nil, 100),
            (Sizing(mode: .flexible, max: 80), 300, 80),
            (Sizing(mode: .flexible, min: 150), 300, 150),
            (Sizing(mode: .flexible, min: 200, max: 150), 300, 200),
        ] as [(Sizing, CGFloat?, CGFloat)]
    )
    func length(sizing: Sizing, proposed: CGFloat?, expected: CGFloat) throws {
        let frames = Frames()
        Self.render(
            Root(proposal: ProposedViewSize(width: proposed, height: 20), frames: frames) {
                AdaptyUIBoxFrameLayout(width: sizing, height: nil, alignment: .topLeading) {
                    ChildProbe(frames: frames) { Color.red.frame(width: 100, height: 20) }
                }
            }
        )
        #expect(try #require(frames.box).width == expected)
    }

    /// A `flexible` box whose `max` cuts the width its content answered
    /// measures the content again at its own width: a text wraps there and
    /// the box is as tall as the wrapped lines, with no length from above too.
    @available(iOS 16.0, *)
    @Test(
        "flexible box with max is as tall as its content wrapped at max",
        arguments: [
            (CGFloat?(nil), CGFloat(60)),
            (300, 60),
            (50, 100),
        ] as [(CGFloat?, CGFloat)]
    )
    func flexibleWraps(proposed: CGFloat?, expected: CGFloat) throws {
        let frames = Frames()
        Self.render(
            Root(proposal: ProposedViewSize(width: proposed, height: nil), frames: frames) {
                AdaptyUIBoxFrameLayout(width: Sizing(mode: .flexible, max: 100), height: nil, alignment: .topLeading) {
                    ChildProbe(frames: frames) { WrappingLines(width: 250, lineHeight: 20) { Color.clear } }
                }
            }
        )
        let box = try #require(frames.box)
        #expect(box.height == expected)
        #expect(try #require(frames.child).height == expected)
    }

    /// A `flexible` box hands its content the proposal: content that takes the
    /// offer fills it up to `max`, content with a width of its own keeps it. In
    /// a cell that sets its length the box takes the cell, whatever its content.
    @available(iOS 16.0, *)
    @Test(
        "flexible box takes its content's answer, or the cell it sits in",
        arguments: [
            // content that takes the offer
            (Sizing(mode: .flexible), CGFloat?(nil), Axis.Set(), CGFloat(300), CGFloat(300)),
            (Sizing(mode: .flexible, max: 150), nil, [], 300, 150),
            // content of 100 in a cell of 300
            (Sizing(mode: .flexible), 100, [], 300, 100),
            (Sizing(mode: .flexible), 100, .horizontal, 300, 300),
            (Sizing(mode: .flexible, max: 150), 100, .horizontal, 300, 150),
            (Sizing(mode: .flexible), 100, .vertical, 300, 100),
            // content of 100 in a cell of 40
            (Sizing(mode: .flexible), 100, .horizontal, 40, 40),
        ] as [(Sizing, CGFloat?, Axis.Set, CGFloat, CGFloat)]
    )
    func flexible(sizing: Sizing, childWidth: CGFloat?, cellAxes: Axis.Set, proposed: CGFloat, expected: CGFloat) throws {
        let frames = Frames()
        Self.render(
            Root(proposal: ProposedViewSize(width: proposed, height: 20), frames: frames) {
                AdaptyUIBoxFrameLayout(width: sizing, height: nil, alignment: .topLeading, cellAxes: cellAxes) {
                    ChildProbe(frames: frames) { Color.red.frame(width: childWidth, height: 20) }
                }
            }
        )
        #expect(try #require(frames.box).width == expected)
    }

    /// A `fill` box that takes the length its stack sets, offered none, answers
    /// its content's width, so a `hug` box around the stack is as wide as the
    /// content, and no height, so it adds nothing to the stack along it. Offered
    /// a length, it takes it.
    @available(iOS 16.0, *)
    @Test(
        "fill box in a stretched stack answers its content across and nothing along",
        arguments: [
            (ProposedViewSize(width: nil, height: nil), CGSize(width: 100, height: 0)),
            (ProposedViewSize(width: 300, height: 50), CGSize(width: 300, height: 50)),
        ] as [(ProposedViewSize, CGSize)]
    )
    func yieldingFill(proposal: ProposedViewSize, expected: CGSize) throws {
        let frames = Frames()
        Self.render(
            Root(proposal: proposal, frames: frames) {
                AdaptyUIBoxFrameLayout(
                    width: Sizing(mode: .fill),
                    height: Sizing(mode: .fill),
                    alignment: .topLeading,
                    yielding: [.horizontal, .vertical]
                ) {
                    ChildProbe(frames: frames) { Color.red.frame(idealWidth: 100, idealHeight: 20) }
                }
            }
        )
        #expect(try #require(frames.box).size == expected)
    }

    /// A child that answers less than the proposal is placed with the proposal it
    /// was measured with, not with its own answer, on the axis without a sizing:
    /// the native frame takes the proposal on the `fill` axis and hands the
    /// child's answer back on the other.
    @available(iOS 16.0, *)
    @Test(
        "Box frame places the child with the proposal it measured with",
        arguments: [
            (Sizing?(nil), Sizing?(Sizing(mode: .fill))),
            (Sizing(mode: .fill), nil),
        ]
    )
    func placesWithTheMeasuredProposal(width: Sizing?, height: Sizing?) throws {
        let log = LayoutProposalTests.Log()
        Self.render(
            Root(proposal: ProposedViewSize(width: 342, height: 138), frames: Frames()) {
                AdaptyUIBoxFrameLayout(width: width, height: height, alignment: .center) {
                    LayoutProposalTests.Recorder(log: log) { Color.clear }
                }
            }
        )

        let placed = try #require(log.placed.last)
        #expect(placed == ProposedViewSize(width: 342, height: 138))
        #expect(log.measured.allSatisfy { $0 == placed })
    }

    #if canImport(UIKit)
    /// A `fill` box is as long as its parent proposes, even when the content is
    /// longer, and the overflow follows the box's alignment: top keeps the top of
    /// the content at the top of the box, bottom its bottom, center splits it.
    @available(iOS 16.0, *)
    @Test(
        "fill box keeps the proposal and aligns overflowing content",
        arguments: [
            (VC.VerticalAlignment.top, CGFloat(0)),
            (.center, -10),
            (.bottom, -20),
        ]
    )
    func fillMaxAlignsOverflow(alignment: VC.VerticalAlignment, childY: CGFloat) throws {
        let frames = Frames()
        let box = VC.Box(
            width: .fill(min: nil, max: nil),
            height: .fill(min: nil, max: nil),
            horizontalAlignment: .left,
            verticalAlignment: alignment,
            content: nil
        )
        Self.render(
            Root(proposal: ProposedViewSize(width: 300, height: 180), frames: frames) {
                ChildProbe(frames: frames) { Color.clear.frame(width: 300, height: 200) }
                    .rangedFrame(box: box)
            }
        )

        let boxFrame = try #require(frames.box)
        let child = try #require(frames.child)
        #expect(boxFrame.height == 180)
        #expect(child.minY == childY)
        #expect(child.height == 200)
    }
    /// The same across: a `fill` box is as wide as its parent proposes, and a
    /// wider content follows `h_align`. Left-to-right only: under right-to-left the
    /// probe records frames in mirrored coordinates, not where they are drawn.
    @available(iOS 16.0, *)
    @Test(
        "fill box keeps the proposal and aligns overflowing content across",
        arguments: [
            (VC.HorizontalAlignment.leading, LayoutDirection.leftToRight, CGFloat(0)),
            (.center, .leftToRight, -150),
            (.trailing, .leftToRight, -300),
            (.left, .leftToRight, 0),
            (.right, .leftToRight, -300),
        ]
    )
    func fillMaxAlignsOverflowAcross(
        alignment: VC.HorizontalAlignment,
        layoutDirection: LayoutDirection,
        childX: CGFloat
    ) throws {
        let frames = Frames()
        let box = VC.Box(
            width: .fill(min: nil, max: nil),
            height: .fill(min: nil, max: nil),
            horizontalAlignment: alignment,
            verticalAlignment: .top,
            content: nil
        )
        Self.render(
            Root(proposal: ProposedViewSize(width: 300, height: 180), frames: frames) {
                ChildProbe(frames: frames) { Color.clear.frame(width: 600, height: 180) }
                    .rangedFrame(box: box)
            }
            .environment(\.layoutDirection, layoutDirection)
        )

        let boxFrame = try #require(frames.box)
        let child = try #require(frames.child)
        #expect(boxFrame.width == 300)
        #expect(child.minX == childX)
        #expect(child.width == 600)
    }

    /// A `hug` box is no longer than its parent proposes: content longer than
    /// that sticks out of it along `h_align`, unclipped and the same size.
    @available(iOS 16.0, *)
    @Test(
        "hug box stays within the proposal and aligns overflowing content",
        arguments: [
            (VC.HorizontalAlignment.leading, CGFloat(0)),
            (.center, -150),
            (.trailing, -300),
        ]
    )
    func hugAlignsOverflow(alignment: VC.HorizontalAlignment, childX: CGFloat) throws {
        let frames = Frames()
        let box = VC.Box(
            width: .hug(min: nil, max: .point(500)),
            height: nil,
            horizontalAlignment: alignment,
            verticalAlignment: .top,
            content: nil
        )
        Self.render(
            Root(proposal: ProposedViewSize(width: 300, height: 180), frames: frames) {
                ChildProbe(frames: frames) { Color.clear.frame(width: 600, height: 180) }
                    .rangedFrame(box: box)
            }
        )

        let boxFrame = try #require(frames.box)
        let child = try #require(frames.child)
        #expect(boxFrame.width == 300)
        #expect(child.minX == childX)
        #expect(child.width == 600)
    }

    /// A `hug` box takes its content's own size: content that takes whatever it
    /// is offered, like the empty box behind a row, does not stretch it to the
    /// parent, alone or as a stack item.
    @available(iOS 16.0, *)
    @Test(
        "hug box takes the content's own size, not what greedy content is offered",
        arguments: [AdaptyUIStackItemAxes(), .vertical],
        [VC.Unit?.none, .point(0)]
    )
    func hugIgnoresGreedyContent(stackItemAxes: AdaptyUIStackItemAxes, min: VC.Unit?) throws {
        let frames = Frames()
        let box = VC.Box(
            width: nil,
            height: .hug(min: min, max: nil),
            horizontalAlignment: .leading,
            verticalAlignment: .top,
            content: nil
        )
        Self.render(
            Root(proposal: ProposedViewSize(width: 300, height: 600), frames: frames) {
                ChildProbe(frames: frames) {
                    ZStack {
                        Color.clear
                        Color.clear.frame(width: 120, height: 40)
                    }
                }
                .rangedFrame(box: box, stackItemAxes: stackItemAxes)
            }
        )

        let boxFrame = try #require(frames.box)
        let child = try #require(frames.child)
        #expect(boxFrame.height == 40)
        #expect(child.height == 40)
    }

    /// A box that hugs its width inside a row takes no more than it is offered and
    /// is as tall as its content at that width: the text wraps instead of pushing
    /// its siblings out.
    @available(iOS 16.0, *)
    @Test("hug width box in a row wraps its text at the offered width")
    func hugWidthWrapsInARow() throws {
        let frames = Frames()
        let box = VC.Box(
            width: .hug(min: .point(0), max: nil),
            height: nil,
            horizontalAlignment: .leading,
            verticalAlignment: .top,
            content: nil
        )
        Self.render(
            Root(proposal: ProposedViewSize(width: 80, height: 400), frames: frames) {
                ChildProbe(frames: frames) {
                    Text("Remind me 2 days before renewal").font(.system(size: 17))
                }
                .rangedFrame(box: box, stackItemAxes: .horizontal)
            }
        )

        let boxFrame = try #require(frames.box)
        let child = try #require(frames.child)
        #expect(boxFrame.width <= 80)
        #expect(boxFrame.height == child.height)
        #expect(boxFrame.height > 30)
    }

    /// A `hug` box shorter than its content places the content at its own height,
    /// the way a text keeps its lines instead of being cut to the box.
    @available(iOS 16.0, *)
    @Test(
        "hug box does not squeeze taller content and aligns it vertically",
        arguments: [
            (VC.VerticalAlignment.top, CGFloat(0)),
            (.center, -12),
            (.bottom, -24),
        ]
    )
    func hugKeepsContentHeight(alignment: VC.VerticalAlignment, childY: CGFloat) throws {
        let frames = Frames()
        let box = VC.Box(
            width: nil,
            height: .hug(min: .point(0), max: nil),
            horizontalAlignment: .leading,
            verticalAlignment: alignment,
            content: nil
        )
        Self.render(
            Root(proposal: ProposedViewSize(width: 100, height: 12), frames: frames) {
                ChildProbe(frames: frames) { SqueezableLines(lines: 36) { Color.clear } }
                    .rangedFrame(box: box)
            }
        )

        let boxFrame = try #require(frames.box)
        let child = try #require(frames.child)
        #expect(boxFrame.height == 12)
        #expect(child.height == 36)
        #expect(child.minY == childY)
    }

    /// A stack of flexible rows shares a proposed height among them evenly, not
    /// by what each needs: a `hug` box places its content with no height, so a
    /// long text keeps the lines it was measured with.
    @available(iOS 16.0, *)
    @Test("hug box places flexible rows at their own heights")
    func hugPlacesRowsAtTheirOwnHeights() throws {
        let frames = Frames()
        let box = VC.Box(
            width: nil,
            height: .hug(min: .point(0), max: nil),
            horizontalAlignment: .leading,
            verticalAlignment: .top,
            content: nil
        )
        let long = "Article nor prepare chicken you him now. Shy merits say advice ten before lovers innate add."
        Self.render(
            Root(proposal: ProposedViewSize(width: 200, height: 600), frames: frames) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) { Color.clear.frame(width: 1); Text("Article.") }
                    HStack(spacing: 0) {
                        Color.clear.frame(width: 1)
                        ChildProbe(frames: frames) { Text(long).font(.system(size: 17)) }
                    }
                }
                .rangedFrame(box: box)
            }
        )

        let child = try #require(frames.child)
        #expect(child.height > 80)
    }

    /// A `fill` box in a row that a `hug` box sizes takes the height the text beside
    /// it sets, whatever its own content would take, as `AdaptyUIStackView` lays
    /// out such a row.
    @available(iOS 16.0, *)
    @Test("fill box in a hugged row takes the row's height, not its content's")
    func fillStretchesToHuggedRow() throws {
        let frames = Frames()
        let hug = VC.Box(
            width: nil,
            height: .hug(min: .point(0), max: nil),
            horizontalAlignment: .leading,
            verticalAlignment: .top,
            content: nil
        )
        let fill = VC.Box(
            width: .fill(min: nil, max: nil),
            height: .fill(min: nil, max: nil),
            horizontalAlignment: .leading,
            verticalAlignment: .top,
            content: nil
        )
        Self.render(
            Root(proposal: ProposedViewSize(width: 300, height: 600), frames: frames) {
                AdaptyUICrossAxisLayout(axes: .vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        Text("Item 2\nDescription").font(.system(size: 17))
                        ChildProbe(frames: frames) {
                            Color.clear.frame(idealWidth: 100, idealHeight: 300)
                        }
                        .rangedFrame(box: fill, stackItemAxes: .horizontal, stretchAxes: .vertical)
                    }
                }
                .rangedFrame(box: hug)
            }
        )

        let box = try #require(frames.box)
        let child = try #require(frames.child)
        #expect(box.height > 30)
        #expect(box.height < 60)
        #expect(child.height == box.height)
    }

    /// A row nested in a `v_stack` is an item of that stack along the height too,
    /// and its `fill` box still takes the row's height, not its content's.
    @available(iOS 16.0, *)
    @Test("fill box in a hugged row nested in a v_stack takes the row's height")
    func fillStretchesInNestedRow() throws {
        let frames = Frames()
        let hug = VC.Box(
            width: nil,
            height: .hug(min: .point(0), max: nil),
            horizontalAlignment: .leading,
            verticalAlignment: .top,
            content: nil
        )
        let fill = VC.Box(
            width: .fill(min: nil, max: nil),
            height: .fill(min: nil, max: nil),
            horizontalAlignment: .leading,
            verticalAlignment: .top,
            content: nil
        )
        Self.render(
            Root(proposal: ProposedViewSize(width: 300, height: 600), frames: frames) {
                VStack(spacing: 0) {
                    AdaptyUICrossAxisLayout(axes: .vertical) {
                        HStack(alignment: .top, spacing: 0) {
                            Text("Item 2\nDescription").font(.system(size: 17))
                            ChildProbe(frames: frames) {
                                Color.clear.frame(idealWidth: 100, idealHeight: 300)
                            }
                            .rangedFrame(box: fill, stackItemAxes: [.horizontal, .vertical], stretchAxes: .vertical)
                        }
                    }
                }
                .rangedFrame(box: hug)
            }
        )

        let box = try #require(frames.box)
        let child = try #require(frames.child)
        #expect(box.height < 60)
        #expect(child.height == box.height)
    }

    /// In a hugged row of `fill` boxes alone, each takes the height of the tallest.
    @available(iOS 16.0, *)
    @Test("fill boxes alone in a hugged row take the tallest one's height")
    func fillBoxesAloneTakeTallest() throws {
        let frames = Frames()
        let hug = VC.Box(
            width: nil,
            height: .hug(min: .point(0), max: nil),
            horizontalAlignment: .leading,
            verticalAlignment: .top,
            content: nil
        )
        let fill = VC.Box(
            width: .fill(min: nil, max: nil),
            height: .fill(min: nil, max: nil),
            horizontalAlignment: .leading,
            verticalAlignment: .top,
            content: nil
        )
        Self.render(
            Root(proposal: ProposedViewSize(width: 300, height: 600), frames: frames) {
                AdaptyUICrossAxisLayout(axes: .vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        ChildProbe(frames: frames) {
                            Color.clear.frame(idealWidth: 100, idealHeight: 100)
                        }
                        .rangedFrame(box: fill, stackItemAxes: .horizontal)
                        Color.clear.frame(idealWidth: 100, idealHeight: 200)
                            .rangedFrame(box: fill, stackItemAxes: .horizontal)
                    }
                }
                .rangedFrame(box: hug)
            }
        )

        let box = try #require(frames.box)
        let child = try #require(frames.child)
        #expect(box.height == 200)
        #expect(child.height == 200)
    }

    /// Without `stretchAxes` the same `fill` box keeps its content's height.
    @available(iOS 16.0, *)
    @Test("fill box outside the stretch rule keeps its content's height")
    func fillKeepsContentHeightWithoutStretch() throws {
        let frames = Frames()
        let hug = VC.Box(
            width: nil,
            height: .hug(min: .point(0), max: nil),
            horizontalAlignment: .leading,
            verticalAlignment: .top,
            content: nil
        )
        let fill = VC.Box(
            width: .fill(min: nil, max: nil),
            height: .fill(min: nil, max: nil),
            horizontalAlignment: .leading,
            verticalAlignment: .top,
            content: nil
        )
        Self.render(
            Root(proposal: ProposedViewSize(width: 300, height: 600), frames: frames) {
                HStack(alignment: .top, spacing: 0) {
                    Text("Item 2\nDescription").font(.system(size: 17))
                    ChildProbe(frames: frames) {
                        Color.clear.frame(idealWidth: 100, idealHeight: 300)
                    }
                    .rangedFrame(box: fill, stackItemAxes: .horizontal)
                }
                .rangedFrame(box: hug)
            }
        )

        let child = try #require(frames.child)
        #expect(child.height == 300)
    }

    /// A box nested in an item of a `flex`, which passes the cell down on one
    /// axis only, still takes the cell only along the axis the `flex` picked.
    /// Outside a `flex` the cell of a `row` sets it.
    @available(iOS 16.0, *)
    @Test(
        "flexible box in a flex cell takes the cell only along the flex's axis",
        arguments: [
            (Axis?.some(.vertical), CGFloat(80)),
            (.horizontal, 300),
            (nil, 300),
        ] as [(Axis?, CGFloat)]
    )
    func flexibleInFlexCell(picked: Axis?, expected: CGFloat) throws {
        let frames = Frames()
        let flexAxis = AdaptyUIFlexAxis()
        flexAxis.axis = picked
        let box = VC.Box(
            width: .flexible(min: nil, max: nil),
            height: nil,
            horizontalAlignment: .leading,
            verticalAlignment: .top,
            content: nil
        )
        Self.render(
            Root(proposal: ProposedViewSize(width: 300, height: 60), frames: frames) {
                Color.red.frame(width: 80, height: 20)
                    .rangedFrame(box: box, stackItemAxes: .cellHorizontal)
                    .environment(\EnvironmentValues.adaptyFlexAxis, picked == nil ? nil : flexAxis)
            }
        )
        #expect(try #require(frames.box).width == expected)
    }
    #endif
}

/// Answers the proposed height up to `lines`, as a text cut by a short proposal.
@available(iOS 16.0, *)
private struct SqueezableLines: Layout {
    let lines: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 100, height: min(proposal.height ?? lines, lines))
    }

    func placeSubviews(in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout ()) {}
}

/// A text `width` wide on one line: offered less, it wraps into lines of
/// `lineHeight`.
@available(iOS 16.0, *)
private struct WrappingLines: Layout {
    let width: CGFloat
    let lineHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
        let offered = min(proposal.width ?? width, width)
        return CGSize(width: offered, height: (width / max(offered, 1)).rounded(.up) * lineHeight)
    }

    func placeSubviews(in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout ()) {}
}
