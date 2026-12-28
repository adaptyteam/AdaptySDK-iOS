//
//  VisibilityPoller.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import UIKit

/// A view that plays something only while it can be seen.
@MainActor
protocol VisibilityPolledView: UIView {
    func checkVisibility()
}

extension UIView {
    /// Whether any part of the view is inside its window, not clipped away by an ancestor, and not hidden
    /// or transparent.
    func computeIsOnScreen() -> Bool {
        computeVisibleShare() > 0
    }

    /// Whether the view is shown rather than peeks out from an edge, as the next page of a pager may.
    func computeIsMostlyOnScreen() -> Bool {
        // Less than a half by a hair, so that rounding does not matter.
        computeVisibleShare() >= 0.49
    }

    /// From 0 to 1, the part of the view that can be seen. The whole is what the window and the clipping
    /// ancestors have room for, so a view larger than they are reaches 1 too.
    private func computeVisibleShare() -> CGFloat {
        guard let window else { return 0 }
        // A hidden or transparent ancestor hides the view too; SwiftUI `.opacity` lands on an ancestor layer.
        var opacity: Float = 1
        // The visible part of the view, in the coordinates of `current`.
        var visible = bounds
        var whole = bounds
        var current: CALayer = layer
        while true {
            if current.isHidden { return 0 }
            opacity *= current.opacity
            // A page of a pager or the content of a scroll view may be inside the window and still cut off.
            if current.masksToBounds || current === window.layer {
                visible = visible.intersection(current.bounds)
                whole.size.width = min(whole.width, current.bounds.width)
                whole.size.height = min(whole.height, current.bounds.height)
            }
            guard !visible.isNull, visible.width > 0.5, visible.height > 0.5 else { return 0 }

            guard current !== window.layer, let parent = current.superlayer else { break }
            visible = current.convert(visible, to: parent)
            whole = current.convert(whole, to: parent)
            current = parent
        }
        guard opacity > 0.01 else { return 0 }
        return (visible.width * visible.height) / (whole.width * whole.height)
    }
}

/// One visibility check, 8 times a second, for every polled view in a window. Scrolling and SwiftUI
/// opacity give a view no callback, so it is polled; the link runs only while some view is in a window.
// ponytail: polls while a finished animation stays on screen; callbacks from the scroll view if that matters.
@MainActor
final class VisibilityPoller: NSObject {
    static let shared = VisibilityPoller()

    private let views = NSHashTable<UIView>.weakObjects()
    private var link: CADisplayLink?

    var isPolling: Bool { link != nil }

    func add(_ view: some VisibilityPolledView) {
        views.add(view)
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFramesPerSecond = 8
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func remove(_ view: some VisibilityPolledView) {
        views.remove(view)
        stopIfIdle()
    }

    func contains(_ view: some VisibilityPolledView) -> Bool {
        views.contains(view)
    }

    @objc private func tick() {
        views.allObjects.forEach { ($0 as? any VisibilityPolledView)?.checkVisibility() }
        stopIfIdle()
    }

    private func stopIfIdle() {
        guard views.allObjects.isEmpty else { return }
        link?.invalidate()
        link = nil
    }
}

#endif
