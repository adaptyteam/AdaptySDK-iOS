//
//  AdaptyUIHostedElementFallback.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import UIKit

// Readiness and surrender of hosted custom elements (D1, D4): the authored fallback, or a
// reservation, stands in until the first usable frame; a slot without one 3 s after it first
// became visible surrenders to the next candidate.

/// Runs `block` on the main thread after `delayMillis`; the returned closure cancels it.
typealias HostedDeadlineSchedule = @MainActor (
    _ delayMillis: Int64,
    _ block: @escaping @MainActor () -> Void
) -> @MainActor () -> Void

/// Readiness of one attach. Ready at the first usable frame, latched; the deadline starts once, at
/// the first visibility, and is never restarted (a re-adoption or a window re-attach is visible again).
@MainActor
final class HostedSlotReadiness {
    /// D4 default, to be re-tuned from first-draw data.
    static let deadlineMillis: Int64 = 3_000

    private let schedule: HostedDeadlineSchedule?
    private let onDeadline: @MainActor () -> Void

    private(set) var isReady = false
    private var isDeadlineStarted = false
    private var cancelDeadline: (@MainActor () -> Void)?
    private var isEnded = false

    /// Without `schedule` there is no deadline (a standalone host).
    init(schedule: HostedDeadlineSchedule?, onDeadline: @escaping @MainActor () -> Void) {
        self.schedule = schedule
        self.onDeadline = onDeadline
    }

    func onVisible() {
        guard !isReady, !isEnded, !isDeadlineStarted, let schedule else { return }
        isDeadlineStarted = true
        cancelDeadline = schedule(Self.deadlineMillis) { [weak self] in
            guard let self else { return }
            cancelDeadline = nil
            if !isReady, !isEnded { onDeadline() }
        }
    }

    /// True when this call made the attach ready.
    func markReady() -> Bool {
        guard !isReady, !isEnded else { return false }
        isReady = true
        cancel()
        return true
    }

    func end() {
        isEnded = true
        cancel()
    }

    private func cancel() {
        cancelDeadline?()
        cancelDeadline = nil
    }
}

extension UIView {
    /// The rect, at least 1 px on each axis (a slot answers 0 × 1 before its first frame), keeps a
    /// positive area inside every clipping ancestor and the window; nothing hidden or transparent
    /// on the way. A slot scrolled out, pushed off screen or detached has none.
    var hasVisibleSlotArea: Bool {
        guard let window else { return false }
        let pixel = 1 / max(window.screen.scale, 1)
        var rect = convert(
            CGRect(x: 0, y: 0, width: max(bounds.width, pixel), height: max(bounds.height, pixel)),
            to: window
        )
        var current: UIView? = self
        while let view = current, view !== window {
            if view.isHidden || view.alpha < 0.01 { return false }
            if view !== self, view.clipsToBounds {
                rect = rect.intersection(view.convert(view.bounds, to: window))
            }
            current = view.superview
        }
        rect = rect.intersection(window.bounds)
        return !rect.isNull && rect.width > 0.0001 && rect.height > 0.0001
    }
}

#endif
