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
    /// Whether any part of the view is inside its window and not hidden or transparent.
    func computeIsOnScreen() -> Bool {
        guard let window, bounds.width > 0, bounds.height > 0 else { return false }
        // A hidden or transparent ancestor hides the view too; SwiftUI `.opacity` lands on an ancestor layer.
        var opacity: Float = 1
        var current: CALayer? = layer
        while let layer = current, layer !== window.layer {
            if layer.isHidden { return false }
            opacity *= layer.opacity
            current = layer.superlayer
        }
        guard opacity > 0.01 else { return false }
        let rect = convert(bounds, to: window).intersection(window.bounds)
        return !rect.isNull && rect.width > 0.5 && rect.height > 0.5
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
