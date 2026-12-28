//
//  AdaptyUILoopingPagerView.swift
//  AdaptyUIBuilder
//
//  A pager that pages endlessly in both directions (`cycle_content: true`).
//
//  World + camera: every page lives for the whole life of the pager (its id is
//  its index, so its state survives), the strip position is a continuous
//  `CGFloat` in pages, and `AdaptyUILoopingPagerLayout` places page `p` into the
//  slot `i ≡ p (mod n)` that falls into a window around the viewport. The strip
//  is moved frame by frame by a `CADisplayLink`, never by `withAnimation`: a
//  page that changes its slot does it in the very frame it is off screen, with
//  no transaction that could animate the jump.
//

#if canImport(UIKit)

import SwiftUI

// MARK: - Curves

extension VC.Animation.Interpolator {
    /// The curve as a function of progress, `t ∈ [0, 1]`. There is no spring among
    /// the interpolators, so every one of them is exact.
    var progress: @Sendable (Double) -> Double {
        switch self {
        case .linear: { $0 }
        // The control points SwiftUI uses for its named curves.
        case .easeInOut: unitBezier(0.42, 0, 0.58, 1)
        case .easeIn: unitBezier(0.42, 0, 1, 1)
        case .easeOut: unitBezier(0, 0, 0.58, 1)
        case let .cubicBezier(x1, y1, x2, y2): unitBezier(x1, y1, x2, y2)
        case .easeInElastic: AdaptyUICustomAnimationFunctions.easeInElastic
        case .easeOutElastic: AdaptyUICustomAnimationFunctions.easeOutElastic
        case .easeInOutElastic: AdaptyUICustomAnimationFunctions.easeInOutElastic
        case .easeInBounce: AdaptyUICustomAnimationFunctions.easeInBounce
        case .easeOutBounce: AdaptyUICustomAnimationFunctions.easeOutBounce
        case .easeInOutBounce: AdaptyUICustomAnimationFunctions.easeInOutBounce
        }
    }
}

/// A CSS-style cubic bezier from (0, 0) to (1, 1): solves x(s) = t by bisection.
private func unitBezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> @Sendable (Double) -> Double {
    { t in
        func bezier(_ s: Double, _ a: Double, _ b: Double) -> Double {
            3 * (1 - s) * (1 - s) * s * a + 3 * (1 - s) * s * s * b + s * s * s
        }
        var lo = 0.0, hi = 1.0, s = t
        for _ in 0 ..< 30 {
            if bezier(s, x1, x2) < t { lo = s } else { hi = s }
            s = (lo + hi) / 2
        }
        return bezier(s, y1, y2)
    }
}

/// A cubic Hermite from 0 to 1 that leaves with slope `m0` and arrives at rest.
/// `m0 = v · duration / distance` makes the snap start at the finger's velocity;
/// above 3 it overshoots, so it is capped there.
private func velocityCurve(m0: Double) -> @Sendable (Double) -> Double {
    let m0 = min(max(m0, 0), 3)
    return { s in
        (s * s * s - 2 * s * s + s) * m0 + (-2 * s * s * s + 3 * s * s)
    }
}

// MARK: - Driver

/// Owns the strip position and moves it once per display frame.
@MainActor
final class AdaptyUILoopingPagerDriver: NSObject, ObservableObject {
    @Published private(set) var position: CGFloat = 0

    // Gesture bookkeeping lives here, not in `@State`, so a drag does not redraw the pager view.
    var dragStart: CGFloat?
    var isHorizontalDrag: Bool?

    private struct Motion {
        let from: CGFloat
        let to: CGFloat
        let duration: TimeInterval
        let curve: @Sendable (Double) -> Double
        var start: CFTimeInterval?
    }

    private var motion: Motion?
    private var link: CADisplayLink?

    var target: CGFloat { motion?.to ?? position }

    func set(_ position: CGFloat) {
        stop()
        self.position = position
    }

    func animate(to target: CGFloat, duration: TimeInterval, curve: @escaping @Sendable (Double) -> Double) {
        stop()
        guard duration > 0, target != position else {
            position = target
            return
        }
        motion = Motion(from: position, to: target, duration: duration, curve: curve)
        let link = CADisplayLink(target: self, selector: #selector(tick))
        // On iPhone the system caps this at 60 Hz unless the host app sets
        // `CADisableMinimumFrameDurationOnPhone` in its Info.plist; the SDK cannot set it.
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Snaps to `target` starting at `velocity`, in pages per second.
    func snap(to target: CGFloat, velocity: CGFloat, duration: TimeInterval) {
        let distance = target - position
        let m0 = abs(distance) > 0.001 ? Double(velocity) * duration / Double(distance) : 0
        animate(to: target, duration: duration, curve: velocityCurve(m0: m0))
    }

    func stop() {
        link?.invalidate()
        link = nil
        motion = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard var motion else { return stop() }
        let now = link.timestamp
        let start = motion.start ?? now
        motion.start = start
        self.motion = motion
        let t = min((now - start) / motion.duration, 1)
        position = motion.from + (motion.to - motion.from) * motion.curve(t)
        guard t >= 1 else { return }

        position = motion.to
        stop()
    }
}

// MARK: - View

/// Built only for two pages or more: with a single page `cycle_content` has no effect.
@MainActor
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUILoopingPagerView<ScreenHolderContent: View>: View {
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

    /// Not `@StateObject`: this view must not redraw on every frame, only the track does.
    @State private var driver = AdaptyUILoopingPagerDriver()
    @State private var dragGuard = AdaptyUIPagerDragGuard()
    @State private var viewportWidth = CGFloat.zero
    @State private var selectedIndex = 0
    @State private var timer: Timer?

    init(
        _ pager: VC.Pager,
        @ViewBuilder screenHolderBuilder: @escaping () -> ScreenHolderContent
    ) {
        self.pager = pager
        self.screenHolderBuilder = screenHolderBuilder
    }

    private var count: Int { pager.content.count }

    private var pageIndexFromBinding: Int {
        guard let variable = pager.pageIndex else { return selectedIndex }
        return Int(stateViewModel.getValue(variable, defaultValue: Int32(0), screen: screen))
    }

    private var pageWidth: CGFloat {
        max(
            pager.pageWidth.valueWith(parent: viewportWidth, screenSize: screenSize.width, safeAreaStart: safeArea.leading, safeAreaEnd: safeArea.trailing)
                - pager.pagePadding.leading.points(screenSize: screenSize.width, safeAreaStart: safeArea.leading, safeAreaEnd: safeArea.trailing)
                - pager.pagePadding.trailing.points(screenSize: screenSize.width, safeAreaStart: safeArea.leading, safeAreaEnd: safeArea.trailing),
            0
        )
    }

    private var step: CGFloat { pageWidth + pager.spacing }

    /// How many times the pages repeat in the strip. A page jumps to the other end
    /// unseen only if the strip is at least a viewport and a page long.
    private var copies: Int {
        guard step > 0 else { return 1 }
        return max(1, Int(((viewportWidth + pageWidth) / (CGFloat(count) * step)).rounded(.up)))
    }

    // Without an `animation` the snap and `page_index` changes take 0.35 s, as SwiftUI's default `.easeInOut`.
    private var transitionDuration: TimeInterval { pager.animation?.pageTransition.duration ?? 0.35 }

    var body: some View {
        viewportWithPageControl
            .contentShape(Rectangle())
            .dragGesture(
                condition: pager.interactionBehavior != .none,
                onChanged: onDragChanged,
                onEnded: onDragEnded
            )
            .onAppear {
                let index = mod(pageIndexFromBinding, count)
                driver.set(CGFloat(index))
                selectedIndex = index
                startAutoScroll()
            }
            .onDisappear {
                stopAutoScroll()
                driver.stop()
            }
            .onChange(of: selectedIndex) { index in
                guard let variable = pager.pageIndex else { return }
                stateViewModel.setPageIndex(index, variable: variable, screen: screen)
            }
            .onChange(of: pageIndexFromBinding) { index in
                guard mod(index, count) != selectedIndex else { return }
                scroll(toPage: mod(index, count), duration: transitionDuration, curve: (pager.animation?.pageTransition.interpolator ?? .easeInOut).progress)
            }
    }

    // MARK: Gesture

    private var directionSign: CGFloat { layoutDirection == .leftToRight ? 1 : -1 }

    private func onDragChanged(_ value: AdaptyUIPagerDragValue) {
        dragGuard.didDrag = true
        let isHorizontal = driver.isHorizontalDrag
            ?? (abs(value.translation.width) >= abs(value.translation.height))
        driver.isHorizontalDrag = isHorizontal
        guard isHorizontal, step > 0 else { return }

        if driver.dragStart == nil {
            // Grabbing a moving strip stops it where it is.
            let current = driver.position
            driver.set(current)
            driver.dragStart = current
            stopAutoScroll()
        }
        driver.set((driver.dragStart ?? 0) - value.translation.width * directionSign / step)
    }

    private func onDragEnded(_ value: AdaptyUIPagerDragValue) {
        Task { @MainActor in dragGuard.didDrag = false }
        let wasHorizontal = driver.isHorizontalDrag ?? false
        driver.isHorizontalDrag = nil
        guard wasHorizontal, step > 0, let start = driver.dragStart else { return }
        driver.dragStart = nil

        let translation = value.translation.width * directionSign
        let projected = value.predictedEndTranslation.width * directionSign
        let target = (start - projected / step).rounded()
        // `projected - translation = v · r / (1 - r) / 1000` for the normal deceleration rate r = 0.998.
        let velocity = -(projected - translation) * 1000 * (1 - 0.998) / 0.998 / step
        // The snap continues the finger's velocity; `page_transition.interpolator` drives autoscroll only.
        driver.snap(to: target, velocity: velocity, duration: transitionDuration)
        selectedIndex = mod(Int(target), count)

        if pager.interactionBehavior == .pauseAnimation {
            resumeAutoScrollAfterInteraction()
        }
    }

    /// The shortest way round to `page`.
    private func scroll(toPage page: Int, duration: TimeInterval, curve: @escaping @Sendable (Double) -> Double) {
        let base = driver.target.rounded()
        var delta = mod(page - mod(Int(base), count), count)
        if delta > count / 2 { delta -= count }
        let target = base + CGFloat(delta)
        driver.animate(to: target, duration: duration, curve: curve)
        selectedIndex = mod(Int(target), count)
    }

    private func handlePageControlTap(index: Int) {
        switch pager.interactionBehavior {
        case .none:
            return
        case .cancelAnimation:
            stopAutoScroll()
        case .pauseAnimation:
            stopAutoScroll()
            resumeAutoScrollAfterInteraction()
        }
        scroll(toPage: index, duration: pager.animation != nil ? 0.3 : 0, curve: VC.Animation.Interpolator.easeInOut.progress)
    }

    // MARK: Autoscroll, always forward

    private func startAutoScroll() {
        guard let config = pager.animation else { return }
        stopAutoScroll()
        timer = Timer.scheduledTimer(withTimeInterval: config.startDelay, repeats: false) { _ in
            Task { @MainActor in
                performNextPageTransition()
                scheduleAutoScroll()
            }
        }
    }

    private func performNextPageTransition() {
        guard let config = pager.animation, driver.dragStart == nil else { return }
        let target = driver.target.rounded() + 1
        driver.animate(to: target, duration: config.pageTransition.duration, curve: config.pageTransition.interpolator.progress)
        selectedIndex = mod(Int(target), count)
    }

    private func scheduleAutoScroll() {
        guard let config = pager.animation else { return }
        timer = Timer.scheduledTimer(
            withTimeInterval: config.pageTransition.duration + config.pageTransition.startDelay,
            repeats: true
        ) { _ in
            Task { @MainActor in performNextPageTransition() }
        }
    }

    private func resumeAutoScrollAfterInteraction() {
        guard let config = pager.animation else { return }
        stopAutoScroll()
        timer = Timer.scheduledTimer(withTimeInterval: config.afterInteractionDelay, repeats: false) { _ in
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

    // MARK: Layout

    @ViewBuilder
    private var viewportWithPageControl: some View {
        if let pageControl = pager.pageControl {
            switch (pageControl.layout, pageControl.verticalAlignment) {
            case (.overlaid, _), (.stacked, .center):
                ZStack(alignment: pageControl.verticalAlignment.swiftUIAlignment) {
                    track
                    pageControlView(pageControl).padding(pageControl.padding)
                }
            case (.stacked, .top):
                VStack(spacing: 0) {
                    pageControlView(pageControl).padding(pageControl.padding)
                    track
                }
            case (.stacked, .bottom):
                VStack(spacing: 0) {
                    track
                    pageControlView(pageControl).padding(pageControl.padding)
                }
            }
        } else {
            track
        }
    }

    private var track: some View {
        let pages = pager.content
        let pagesHaveOwnHeight: Bool = switch pager.pageHeight {
        case .fixed: true
        case let .parent(fraction): fraction != 1
        }
        let count = count
        return AdaptyUILoopingPagerTrack(
            driver: driver,
            pager: pager,
            screenSize: screenSize,
            safeArea: safeArea
        ) {
            // A copy of a page is a separate view with its own state (video, animations).
            ForEach(0 ..< count * copies, id: \.self) { idx in
                AdaptyUIPagerPageSlot(exact: pagesHaveOwnHeight) {
                    AdaptyUIElementView(pages[idx % count], screenHolderBuilder: screenHolderBuilder)
                        .declaringProposal(.horizontal, unspecified: false)
                        .declaringProposal(.vertical, unspecified: pagesHaveOwnHeight ? false : nil)
                }
                .clipped()
            }
        }
        .environment(\.adaptyPagerDragGuard, dragGuard)
        .onGeometrySizeChange { viewportWidth = $0.width }
        // A page jumps between the ends of the window around the viewport, so
        // nothing outside the viewport may show. Only the sides are clipped.
        // Pages are moved to another slot out of sight, so nothing may be drawn past the pager's bounds.
        // Unlike the pager without `cycle_content`, neighbours do not show past its edges: to peek them, make the
        // pager wide and inset the pages with `page_padding`.
        .mask { Rectangle().padding(.vertical, -10000) }
    }

    private func pageControlView(_ pageControl: VC.Pager.PageControl) -> some View {
        HStack(spacing: pageControl.spacing) {
            ForEach(0 ..< count, id: \.self) { idx in
                Circle()
                    .fill(
                        asset: assetsViewModel.resolvedAsset(
                            idx == selectedIndex ? pageControl.selectedColor : pageControl.color,
                            mode: colorScheme.toVCMode,
                            screen: screen
                        ).asColorOrGradientOrImageAsset
                    )
                    .frame(width: pageControl.dotSize, height: pageControl.dotSize)
                    .onTapGesture { handlePageControlTap(index: idx) }
            }
        }
    }
}

private func mod(_ a: Int, _ n: Int) -> Int {
    guard n > 0 else { return 0 }
    return ((a % n) + n) % n
}

/// The only view that observes the driver: it redraws every frame, while the
/// pages, built once by its parent, reach it as a ready value.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
private struct AdaptyUILoopingPagerTrack<Content: View>: View {
    @ObservedObject var driver: AdaptyUILoopingPagerDriver
    let pager: VC.Pager
    let screenSize: CGSize
    let safeArea: EdgeInsets
    @ViewBuilder let content: Content

    var body: some View {
        AdaptyUILoopingPagerLayout(pager: pager, screenSize: screenSize, safeArea: safeArea, position: driver.position) {
            content
        }
    }
}

// MARK: - Layout

/// Places the pages of a looping pager. Sizes as `AdaptyUIPagerLayout` does;
/// edge page overrides are ignored.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUILoopingPagerLayout: Layout {
    let pager: VC.Pager
    let screenSize: CGSize
    let safeArea: EdgeInsets
    /// The strip position in pages: page `k` rests at the leading padding when `position == k`.
    let position: CGFloat

    private var base: AdaptyUIPagerLayout {
        AdaptyUIPagerLayout(pager: pager, screenSize: screenSize, safeArea: safeArea, currentPage: 0, dragOffset: 0)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        base.geometry(proposal, subviews).viewport
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let g = base.geometry(ProposedViewSize(width: bounds.width, height: proposal.height), subviews)
        let n = subviews.count
        let step = g.pageWidth + pager.spacing
        guard n > 0, step > 0 else { return }

        // Every page sits in the window [a, a + n·step) of leading x, relative to
        // the viewport. With n·step ≥ width + pageWidth a page at either end of it
        // is off screen; the slack is split between the two ends.
        let slack = max(0, CGFloat(n) * step - bounds.width - g.pageWidth)
        let a = -g.pageWidth - slack / 2
        let firstSlot = Int((position + (a - g.padding.leading) / step).rounded(.up))
        let area = bounds.height - g.padding.top - g.padding.bottom

        for (page, subview) in subviews.enumerated() {
            let slot = firstSlot + mod(page - firstSlot, n)
            let x = bounds.minX + g.padding.leading + (CGFloat(slot) - position) * step
            if let exact = g.exactPageHeight {
                subview.place(
                    at: CGPoint(x: x, y: bounds.minY + g.padding.top),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: g.pageWidth, height: exact)
                )
            } else {
                subview.place(
                    at: CGPoint(x: x, y: bounds.minY + g.padding.top + area / 2),
                    anchor: .leading,
                    proposal: ProposedViewSize(width: g.pageWidth, height: g.pageProposalHeight)
                )
            }
        }
    }

    func explicitAlignment(of _: HorizontalAlignment, in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGFloat? {
        nil
    }

    func explicitAlignment(of _: VerticalAlignment, in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGFloat? {
        nil
    }
}

#endif
