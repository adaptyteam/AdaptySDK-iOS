//
//  AspectFillLayoutTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@testable import AdaptyUIBuilder
import SwiftUI
import Testing
import UIKit

/// The frame of a filling video: the proposal where both lengths are proposed,
/// the aspect ratio's length on an axis without one.
@Suite(
    "AdaptyUIBuilder Tests",
    .component("AdaptyUIBuilder"),
    .epic("Video"),
    .feature("Aspect Fill"),
    .risk(.high),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic)
)
@MainActor
struct AspectFillLayoutTests {
    final class Measured {
        var size: CGSize?
    }

    /// Records what its child answers to exactly `proposal`.
    @available(iOS 16.0, *)
    struct Root: Layout {
        let proposal: ProposedViewSize
        let measured: Measured

        func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
            proposal.replacingUnspecifiedDimensions()
        }

        func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
            guard let child = subviews.first else { return }
            measured.size = child.sizeThatFits(proposal)
            child.place(at: bounds.origin, proposal: proposal)
        }
    }

    @available(iOS 16.0, *)
    static func size(_ proposal: ProposedViewSize) -> CGSize? {
        let measured = Measured()
        let root = Root(proposal: proposal, measured: measured) {
            AdaptyUIAspectFillLayout {
                Color.clear.aspectRatio(750.0 / 848.0, contentMode: .fill)
            }
        }
        .frame(width: 1200, height: 1200, alignment: .topLeading)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1200, height: 1200))
        window.rootViewController = UIHostingController(rootView: root)
        window.makeKeyAndVisible()
        window.rootViewController?.view.layoutIfNeeded()
        window.isHidden = true
        return measured.size
    }

    @available(iOS 16.0, *)
    @Test(
        "Aspect fill takes the proposal or keeps the ratio",
        arguments: [
            // A slot shorter than the video's aspect: the video stays in it (ADP-8085).
            (CGFloat?(820), CGFloat?(865), CGSize(width: 820, height: 865)),
            (820, 0, CGSize(width: 820, height: 0)),
            // No height proposed: the height of the aspect ratio, as before.
            (820, nil, CGSize(width: 820, height: 820 * 848.0 / 750.0)),
        ]
    )
    func sizes(width: CGFloat?, height: CGFloat?, expected: CGSize) throws {
        let size = try #require(Self.size(ProposedViewSize(width: width, height: height)))
        #expect(abs(size.width - expected.width) < 0.5 && abs(size.height - expected.height) < 0.5, "\(size)")
    }
}

#endif
