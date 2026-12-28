//
//  View+FirstAppearOnScreen.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import SwiftUI
import UIKit

public extension View {
    /// Calls `action` once, when half of the view can be seen for the first time. For a view
    /// larger than the screen, or than the container that clips it, that is half of the space it has.
    ///
    /// Unlike `onAppear`, which SwiftUI calls as soon as the view is created, this one waits
    /// while the view is on a pager page that is not shown yet or only peeks out, is scrolled
    /// off the screen, or is hidden or transparent. For a custom element that plays something on its own.
    ///
    /// A view that SwiftUI creates anew, such as one with another `id`, calls `action` again.
    func onFirstAppearOnScreen(perform action: @escaping @MainActor () -> Void) -> some View {
        background(FirstAppearOnScreenProbe(action: action).accessibilityHidden(true))
    }
}

private struct FirstAppearOnScreenProbe: UIViewRepresentable {
    let action: @MainActor () -> Void

    func makeUIView(context _: Context) -> FirstAppearOnScreenView {
        .init()
    }

    func updateUIView(_ view: FirstAppearOnScreenView, context _: Context) {
        view.action = action
    }
}

final class FirstAppearOnScreenView: UIView, VisibilityPolledView {
    var action: (@MainActor () -> Void)?
    private var hasAppeared = false

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            VisibilityPoller.shared.remove(self)
        } else if !hasAppeared {
            VisibilityPoller.shared.add(self)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        checkVisibility()
    }

    func checkVisibility() {
        guard !hasAppeared, computeIsMostlyOnScreen() else { return }
        hasAppeared = true
        VisibilityPoller.shared.remove(self)
        // A layout pass may be a part of a SwiftUI update, where state must not change.
        DispatchQueue.main.async { [self] in action?() }
    }
}

#endif
