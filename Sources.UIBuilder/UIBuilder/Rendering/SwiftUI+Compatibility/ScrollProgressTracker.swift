//
//  ScrollProgressTracker.swift
//  AdaptyUIBuilder
//
//  Created by Adapty on 24.03.2026.
//

#if canImport(UIKit)

import SwiftUI

enum ScrollActionKind {
    case main
    case footer
}

/// Sends the positions of a scroll as often as the screen can take them, see
/// `ScrollProgressPacing`. The last one is always sent, even if the scroll stops in a pause.
@MainActor
private final class ScrollProgressSender {
    private var pacing = ScrollProgressPacing()
    private var latest: (progress: Double, send: (Double) -> Void)?
    private var postponed: DispatchWorkItem?
    private var observer: CFRunLoopObserver?

    func submit(_ progress: Double, send: @escaping (Double) -> Void) {
        latest = (progress, send)
        sendLatest()
    }

    func cancel() {
        latest = nil
        postponed?.cancel()
        postponed = nil
    }

    private func sendLatest() {
        postponed?.cancel()
        postponed = nil
        guard let latest else { return }

        let now = ProcessInfo.processInfo.systemUptime
        guard let delay = pacing.delay(of: latest.progress, at: now) else { return }
        guard delay <= 0 else {
            let item = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.sendLatest() }
            }
            postponed = item
            // While the scroll moves, its next position comes with the next frame. This one
            // is for a scroll that has stopped: between frames it would cost one more.
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + ScrollProgressPacing.maxPause, execute: item)
            return
        }

        pacing.didSend(latest.progress, at: now)
        measureCost()
        latest.send(latest.progress)
    }

    /// SwiftUI updates the screen later than the variable is set, before the main run loop
    /// goes to sleep. The time of the thread and not of the clock: the loop may have slept
    /// in between.
    private func measureCost() {
        guard observer == nil else { return }
        let start = Self.threadTime
        let observer = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, false, .max
        ) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.observer = nil
                self.pacing.didMeasure(cost: Self.threadTime - start)
            }
        }
        self.observer = observer
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private static var threadTime: TimeInterval {
        Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9
    }
}

@MainActor
private struct ScrollProgressTrackerModifier: ViewModifier {
    let kind: ScrollActionKind
    let scrollCoordinateSpaceName: String
    let viewportHeight: CGFloat

    @EnvironmentObject var stateViewModel: AdaptyUIStateViewModel
    @Environment(\.adaptyScreenInstance) var screen: VS.ScreenInstance

    @State private var sender = ScrollProgressSender()

    private var scrollVariable: VC.Variable? {
        switch kind {
        case .main:
            screen.configuration.contentScrollValue
        case .footer:
            screen.configuration.footerScrollValue
        }
    }

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { proxy in
                    let frame = proxy.frame(in: .named(scrollCoordinateSpaceName))
                    let contentHeight = frame.height
                    let offset = -frame.minY
                    let scrollableHeight = contentHeight - viewportHeight
                    Color.clear
                        .onChange(of: frame.origin.y) { _ in
                            dismissKeyboardIfNeeded()

                            guard let variable = scrollVariable else { return }
                            let currentFrame = proxy.frame(in: .named(scrollCoordinateSpaceName))
                            let currentOffset = -currentFrame.minY
                            let currentScrollable = currentFrame.height - viewportHeight
                            guard currentScrollable > 0 else { return }
                            let progress = min(max(currentOffset / currentScrollable, 0.0), 1.0)
                            handleProgressChange(progress, variable: variable)
                        }
                        .onAppear {
                            guard scrollableHeight > 0, let variable = scrollVariable else { return }
                            let progress = min(max(offset / scrollableHeight, 0.0), 1.0)
                            handleProgressChange(progress, variable: variable)
                        }
                        .onDisappear { sender.cancel() }
                }
            }
    }

    private func dismissKeyboardIfNeeded() {
        guard stateViewModel.focusedId != nil,
              !stateViewModel.isAutoScrollingToFocus else { return }
        stateViewModel.changeFocus(to: nil)
    }

    private func handleProgressChange(_ progress: Double, variable: VC.Variable) {
        sender.submit(progress) { [stateViewModel, screen] progress in
            stateViewModel.setScrollProgress(
                progress,
                variable: variable,
                screen: screen
            )
        }
    }
}

extension View {
    @ViewBuilder
    func scrollProgressTracker(
        kind: ScrollActionKind,
        coordinateSpaceName: String,
        viewportHeight: CGFloat
    ) -> some View {
        modifier(ScrollProgressTrackerModifier(
            kind: kind,
            scrollCoordinateSpaceName: coordinateSpaceName,
            viewportHeight: viewportHeight
        ))
    }
}

#endif
