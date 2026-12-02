//
//  AdaptyUIPagerView.swift
//
//
//  Created by Aleksey Goncharov on 30.05.2024.
//

#if canImport(UIKit)

import SwiftUI

extension VC.VerticalAlignment {
    var swiftUIAlignment: Alignment {
        switch self {
        case .top: .top
        case .center: .center
        case .bottom: .bottom
        }
    }
}

extension VC.Pager.Length {
    func valueWith(parent: Double, screenSize: Double, safeAreaStart: Double, safeAreaEnd: Double) -> CGFloat {
        switch self {
        case let .fixed(unit): unit.points(screenSize: screenSize, safeAreaStart: safeAreaStart, safeAreaEnd: safeAreaEnd)
        case let .parent(value): parent * value
        }
    }
}

extension VC.Transition {
    var swiftUIAnimation: Animation {
        interpolator.createAnimation(duration: duration)
    }
}

/// What the pager reads from a drag, whichever recognizer produced it.
struct AdaptyUIPagerDragValue {
    var translation: CGSize
    var predictedEndTranslation: CGSize
}

extension View {
    @ViewBuilder
    func dragGesture(condition: Bool,
                     onChanged: @escaping (AdaptyUIPagerDragValue) -> Void,
                     onEnded: @escaping (AdaptyUIPagerDragValue) -> Void) -> some View
    {
        if !condition {
            self
        } else {
            #if os(visionOS)
            // UIGestureRecognizerRepresentable is unavailable in visionOS.
            swiftUIDragGesture(onChanged: onChanged, onEnded: onEnded)
            #else
            if #available(iOS 18.0, *) {
                gesture(AdaptyUIPagerPanGesture(onChanged: onChanged, onEnded: onEnded))
            } else {
                swiftUIDragGesture(onChanged: onChanged, onEnded: onEnded)
            }
            #endif
        }
    }

    /// A SwiftUI drag cannot hand a vertical swipe back to an enclosing
    /// scroll view: a scroll that starts on the pager does not move.
    private func swiftUIDragGesture(onChanged: @escaping (AdaptyUIPagerDragValue) -> Void,
                                    onEnded: @escaping (AdaptyUIPagerDragValue) -> Void) -> some View
    {
        simultaneousGesture(
            DragGesture()
                .onChanged { onChanged(.init($0)) }
                .onEnded { onEnded(.init($0)) }
        )
    }
}

private extension AdaptyUIPagerDragValue {
    init(_ value: DragGesture.Value) {
        self.init(translation: value.translation, predictedEndTranslation: value.predictedEndTranslation)
    }
}

/// The pager's swipe as a UIKit pan, so that it takes part in UIKit gesture
/// arbitration. It begins only on a horizontal movement; on a vertical one it
/// fails at once and an enclosing scroll view, which waits for it, scrolls.
/// This is how UIKit settles a horizontal scroll view inside a vertical one.
#if !os(visionOS)
@available(iOS 18.0, *)
struct AdaptyUIPagerPanGesture: UIGestureRecognizerRepresentable {
    let onChanged: (AdaptyUIPagerDragValue) -> Void
    let onEnded: (AdaptyUIPagerDragValue) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        // The axis is settled when the pan begins, so only the horizontal part counts.
        let translation = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed:
            onChanged(.init(translation: CGSize(width: translation, height: 0), predictedEndTranslation: .zero))
        case .ended:
            // Where a UIScrollView with the normal deceleration rate would stop.
            let rate = UIScrollView.DecelerationRate.normal.rawValue
            let projected = translation + pan.velocity(in: pan.view).x / 1000 * rate / (1 - rate)
            onEnded(.init(translation: CGSize(width: translation, height: 0), predictedEndTranslation: CGSize(width: projected, height: 0)))
        case .cancelled, .failed:
            onEnded(.init(translation: CGSize(width: translation, height: 0), predictedEndTranslation: CGSize(width: translation, height: 0)))
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        func gestureRecognizer(
            _: UIGestureRecognizer,
            shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}
#endif

/// Set while a drag is in progress on a pager, so that a full-size button on its
/// page does not fire its action when the drag is released over it. The flag
/// lives in the pager, not in the button: a drag gesture on the button would take
/// the touch from an enclosing scroll view. A reference type keeps the flag out
/// of the view state — mutating it must not redraw the pages.
@MainActor
final class AdaptyUIPagerDragGuard {
    var didDrag = false
}

struct AdaptyUIPagerDragGuardKey: EnvironmentKey {
    static let defaultValue: AdaptyUIPagerDragGuard? = nil
}

extension EnvironmentValues {
    var adaptyPagerDragGuard: AdaptyUIPagerDragGuard? {
        get { self[AdaptyUIPagerDragGuardKey.self] }
        set { self[AdaptyUIPagerDragGuardKey.self] = newValue }
    }
}

fileprivate let pageControllTapAnimationDuration = 0.3

@MainActor
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIPagerView<ScreenHolderContent: View>: View {
    @EnvironmentObject
    private var assetsViewModel: AdaptyUIAssetsViewModel
    @Environment(\.layoutDirection)
    private var layoutDirection: LayoutDirection
    @Environment(\.adaptyScreenSize)
    private var screenSize: CGSize
    @Environment(\.adaptySafeAreaInsets)
    private var safeArea: EdgeInsets
    @Environment(\.colorScheme)
    private var colorScheme: ColorScheme
    @Environment(\.adaptyScreenInstance)
    private var screen: VS.ScreenInstance
    @EnvironmentObject
    var stateViewModel: AdaptyUIStateViewModel

    private let pager: VC.Pager
    private let screenHolderBuilder: () -> ScreenHolderContent

    private var pageIndexFromBinding: Int {
        guard let variable = pager.pageIndex else { return currentPage }
        return Int(stateViewModel.getValue(variable, defaultValue: Int32(0), screen: screen))
    }

    private var clampedPageIndexFromBinding: Int {
        max(0, min(pageIndexFromBinding, pager.content.count - 1))
    }

    // We had to introduce this additional State variable to workaround weird SwiftUI crash caused animated currentPage change
    // PageControl now relies on currentPageSelectedIndex variable which is updating outside of withAnimation block
    @State private var currentPageSelectedIndex: Int = 0
    @State private var currentPage: Int = 0 {
        didSet {
            Task { @MainActor in
                currentPageSelectedIndex = currentPage
            }
        }
    }

    @State private var offset = CGFloat.zero
    @State private var viewportWidth = CGFloat.zero
    @State private var isHorizontalDrag: Bool?
    @State private var dragGuard = AdaptyUIPagerDragGuard()
    @State private var isInteracting = false
    @State private var timer: Timer?

    init(
        _ pager: VC.Pager,
        @ViewBuilder screenHolderBuilder: @escaping () -> ScreenHolderContent
    ) {
        self.pager = pager
        self.screenHolderBuilder = screenHolderBuilder
    }

    @ViewBuilder
    private func viewportWithPageControl(onPageDotTap: @escaping (Int) -> Void) -> some View {
        if let pageControl = pager.pageControl {
            // A stacked page control has no strip to sit in at the centre, so it
            // overlays the pages there, as the Android SDK draws it.
            switch (pageControl.layout, pageControl.verticalAlignment) {
            case (.overlaid, _), (.stacked, .center):
                ZStack(alignment: pageControl.verticalAlignment.swiftUIAlignment) {
                    pagerView
                    pageControlView(pageControl, onDotTap: onPageDotTap)
                        .padding(pageControl.padding)
                }
            case (.stacked, .top):
                VStack(spacing: 0.0) {
                    pageControlView(pageControl, onDotTap: onPageDotTap)
                        .padding(pageControl.padding)
                    pagerView
                }
            case (.stacked, .bottom):
                VStack(spacing: 0.0) {
                    pagerView
                    pageControlView(pageControl, onDotTap: onPageDotTap)
                        .padding(pageControl.padding)
                }
            }
        } else {
            pagerView
        }
    }

    var body: some View {
        viewportWithPageControl {
            handlePageControlTap(index: $0)
        }
        // A swipe starts anywhere in the pager, the page control included.
        // SwiftUI hit-tests only drawn content, so without the shape a drag
        // that started on a transparent part of a page did nothing.
        .contentShape(Rectangle())
        .dragGesture(
            condition: pager.interactionBehavior != .none,
            onChanged: { value in
                dragGuard.didDrag = true

                let isHorizontal = isHorizontalDrag
                    ?? (abs(value.translation.width) >= abs(value.translation.height))
                isHorizontalDrag = isHorizontal
                guard isHorizontal else { return }

                offset = value.translation.width * (layoutDirection == .leftToRight ? 1.0 : -1.0)
                isInteracting = true
                stopAutoScroll() // Stop the autoscroll while interacting
            },
            onEnded: { value in
                // Reset after the release has reached the button under the finger.
                Task { @MainActor in dragGuard.didDrag = false }

                let wasHorizontal = isHorizontalDrag ?? false
                isHorizontalDrag = nil
                guard wasHorizontal else { return }

                let width = pageWidth(viewportWidth: viewportWidth)
                withAnimation(pager.animation?.pageTransition.swiftUIAnimation ?? .easeInOut) {
                    offset = value.predictedEndTranslation.width * (layoutDirection == .leftToRight ? 1.0 : -1.0)
                    if width > 0 {
                        currentPage -= Int((offset / width).rounded())
                    }
                    currentPage = max(0, min(currentPage, pager.content.count - 1))
                    offset = 0
                    isInteracting = false

                    if pager.interactionBehavior == .pauseAnimation {
                        resumeAutoScrollAfterInteraction()
                    }
                }
            }
        )
        .onAppear {
            currentPage = clampedPageIndexFromBinding
            startAutoScroll()
        }
        .onDisappear {
            stopAutoScroll()
        }
        .onChange(of: currentPage) { newPage in
            handlePageChanged(to: newPage)
        }
        .onChange(of: pageIndexFromBinding) { _ in
            let clamped = clampedPageIndexFromBinding
            guard clamped != currentPage else { return }
            withAnimation(pager.animation?.pageTransition.swiftUIAnimation ?? .easeInOut) {
                currentPage = clamped
            }
        }
    }

    private func handlePageControlTap(index: Int) {
        let shouldScheduleAutoscroll: Bool

        switch pager.interactionBehavior {
        case .none:
            shouldScheduleAutoscroll = false
            return
        case .cancelAnimation:
            shouldScheduleAutoscroll = false
            stopAutoScroll()
        case .pauseAnimation:
            shouldScheduleAutoscroll = true
            stopAutoScroll()
        }

        if pager.animation != nil {
            withAnimation(
                .easeInOut(
                    duration: pageControllTapAnimationDuration
                )
            ) {
                currentPage = index
            }
            if shouldScheduleAutoscroll {
                resumeAutoScrollAfterInteraction()
            }
        } else {
            currentPage = index
            if shouldScheduleAutoscroll {
                resumeAutoScrollAfterInteraction()
            }
        }
    }

    /// View for the Pager. `AdaptyUIPagerLayout` sizes the viewport and places the pages.
    private var pagerView: some View {
        let pages = pager.content
        let pagesHaveOwnHeight: Bool = switch pager.pageHeight {
        case .fixed: true
        case let .parent(fraction): fraction != 1
        }
        return AdaptyUIPagerLayout(
            pager: pager,
            screenSize: screenSize,
            safeArea: safeArea,
            currentPage: currentPage,
            dragOffset: offset
        ) {
            ForEach(0 ..< pages.count, id: \.self) { idx in
                AdaptyUIPagerPageSlot(exact: pagesHaveOwnHeight) {
                    AdaptyUIElementView(
                        pages[idx],
                        screenHolderBuilder: screenHolderBuilder
                    )
                    // A page hands its width down; its height only when the pager gives one.
                    .declaringProposal(.horizontal, unspecified: false)
                    .declaringProposal(.vertical, unspecified: pagesHaveOwnHeight ? false : nil)
                }
                .clipped()
            }
        }
        .environment(\.adaptyPagerDragGuard, dragGuard)
        .onGeometrySizeChange { viewportWidth = $0.width }
    }

    /// The page width in a viewport of this width, as `AdaptyUIPagerLayout` computes it.
    private func pageWidth(viewportWidth: CGFloat) -> CGFloat {
        pager.pageWidth.valueWith(parent: viewportWidth, screenSize: screenSize.width, safeAreaStart: safeArea.leading, safeAreaEnd: safeArea.trailing)
            - pager.pagePadding.leading.points(screenSize: screenSize.width, safeAreaStart: safeArea.leading, safeAreaEnd: safeArea.trailing)
            - pager.pagePadding.trailing.points(screenSize: screenSize.width, safeAreaStart: safeArea.leading, safeAreaEnd: safeArea.trailing)
    }

    private func pageControlView(
        _ pageControl: VC.Pager.PageControl,
        onDotTap: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: pageControl.spacing) {
            ForEach(0 ..< pager.content.count, id: \.self) { idx in
                Circle()
                    .fill(
                        asset: assetsViewModel.resolvedAsset(
                            idx == currentPageSelectedIndex ? pageControl.selectedColor : pageControl.color,
                            mode: colorScheme.toVCMode,
                            screen: screen
                        ).asColorOrGradientOrImageAsset
                    )
                    .frame(width: pageControl.dotSize,
                           height: pageControl.dotSize)
                    .onTapGesture {
                        onDotTap(idx)
                    }
            }
        }
    }

    private func startAutoScroll() {
        guard let config = pager.animation else { return }

        stopAutoScroll()
        timer = Timer.scheduledTimer(
            withTimeInterval: config.startDelay,
            repeats: false
        ) { _ in
            Task { @MainActor in
                performNextPageTransition()
                scheduleAutoScroll()
            }
        }
    }

    private func performNextPageTransition() {
        guard let config = pager.animation else { return }
        guard !isInteracting else { return }

        if currentPage < pager.content.count - 1 {
            withAnimation(config.pageTransition.swiftUIAnimation) {
                currentPage += 1
            }
        } else if let repeatTransition = config.repeatTransition {
            withAnimation(repeatTransition.swiftUIAnimation) {
                currentPage = 0
            }
        } else {
            stopAutoScroll()
        }
    }

    private func scheduleAutoScroll() {
        guard let config = pager.animation else { return }

        timer = Timer.scheduledTimer(
            withTimeInterval: config.pageTransition.duration + config.pageTransition.startDelay,
            repeats: true
        ) { _ in
            Task { @MainActor in
                performNextPageTransition()
            }
        }
    }

    private func resumeAutoScrollAfterInteraction() {
        guard let config = pager.animation else { return }

        stopAutoScroll()
        timer = Timer.scheduledTimer(
            withTimeInterval: config.afterInteractionDelay,
            repeats: false
        ) { _ in
            Task { @MainActor in
                performNextPageTransition()
                scheduleAutoScroll()
            }
        }
    }

    private func stopAutoScroll() {
        timer?.invalidate()
        timer = nil
    }

    private func handlePageChanged(to newPage: Int) {
        if let pageIndexVariable = pager.pageIndex {
            stateViewModel.setPageIndex(
                newPage,
                variable: pageIndexVariable,
                screen: screen
            )
        }
    }
}

#endif
