//
//  AdaptyUIHostedElementHost.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import SwiftUI
import UIKit

// Host of hosted custom elements: one renderer per attach, an SDK-owned mount point and the
// binding lease. Inside a flow the attachment outlives transient view lifetime (window detach,
// SwiftUI re-creating the representable); it ends when the occurrence leaves the rendered
// configuration, on `releaseHostedElements()`, or when the owning view model is deallocated.
// Release is not terminal: an element mounted afterwards gets a fresh attachment.
// A surrender (D1) latches the occurrence to its next candidate for the flow's lifetime.

/// One occurrence of a custom element in a flow: a screen instance and the element in it.
/// Two elements with the same type and id in one screen instance share an occurrence.
struct HostedElementOccurrence: Hashable {
    let screenInstanceId: String
    let customType: String
    let customId: String
}

/// SwiftUI identity of a hosted slot: an occurrence as claimed by one composite. After a surrender
/// the next composite claiming the occurrence gets a fresh slot (sizing, frame view, attachment).
struct HostedSlotIdentity: Hashable {
    let occurrence: HostedElementOccurrence
    let claimant: ObjectIdentifier
}

// MARK: - Host width

private struct AdaptyUICustomElementsHostWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    /// Width of the flow view in points, published by the flow root; `nil` outside a flow.
    var adaptyCustomElementsHostWidth: CGFloat? {
        get { self[AdaptyUICustomElementsHostWidthKey.self] }
        set { self[AdaptyUICustomElementsHostWidthKey.self] = newValue }
    }
}

extension View {
    func withCustomElementsHostWidth(_ width: CGFloat?) -> some View {
        environment(\.adaptyCustomElementsHostWidth, width)
    }
}

// MARK: - Width source

private struct AdaptyUICustomElementWidthSourceKey: EnvironmentKey {
    static let defaultValue = AdaptySlotWidthSource.unknown
}

extension EnvironmentValues {
    /// Width policy of the box directly around an element; `AdaptyUIElementView` takes it for
    /// itself and clears it for everything it renders.
    var adaptyCustomElementWidthSource: AdaptySlotWidthSource {
        get { self[AdaptyUICustomElementWidthSourceKey.self] }
        set { self[AdaptyUICustomElementWidthSourceKey.self] = newValue }
    }
}

extension VC.Box.Length? {
    /// `shrink` hugs the content; any other length comes from the parent; none is unknown.
    var hostedWidthSource: AdaptySlotWidthSource {
        switch self {
        case .shrinkable: .content
        case .fixed, .flexible, .fillMax: .parent
        case nil: .unknown
        }
    }
}

// MARK: - Registry

/// Hosted attachments of one flow, keyed by occurrence. Owned by `AdaptyUICustomElementsViewModel`.
@MainActor
final class AdaptyUIHostedElementRegistry {
    /// Kept apart from the registry so that `deinit` can dispose the attachments.
    private final class Store: @unchecked Sendable {
        var attachments: [HostedElementOccurrence: HostedSlotAttachment] = [:]

        @MainActor
        func disposeAll() {
            let ended = attachments.values
            attachments.removeAll()
            ended.forEach { $0.dispose() }
        }
    }

    private let store = Store()

    /// Clock, timers and script hand-off of the sends of attachments created from now on.
    var sendEnvironment = HostedSendEnvironment.live

    /// Timer of the readiness deadline (D4) of attachments created from now on.
    var deadlineSchedule: HostedDeadlineSchedule = HostedSendEnvironment.live.schedule

    /// An occurrence was latched to its next candidate: the owner re-renders the custom elements.
    var onSurrenderLatched: (@MainActor () -> Void)?

    /// D1 latches: per occurrence, the composites (renderer registrations) that surrendered it. Kept
    /// for the flow's lifetime, across window detach and `release()`; a new registration may claim again.
    private var latches: [HostedElementOccurrence: Set<ObjectIdentifier>] = [:]

    deinit {
        let store = store
        if Thread.isMainThread {
            MainActor.assumeIsolated { store.disposeAll() }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { store.disposeAll() } }
        }
    }

    func surrenderedClaimants(of occurrence: HostedElementOccurrence) -> Set<ObjectIdentifier> {
        latches[occurrence] ?? []
    }

    /// The attachment of `occurrence` without adopting it: a slot view asks before its frame exists.
    func peek(_ occurrence: HostedElementOccurrence) -> HostedSlotAttachment? {
        store.attachments[occurrence]
    }

    /// The live attachment of `occurrence`, adopted again, or a new one: the factory runs and the
    /// renderer gets `attached`. `claimant` is the composite that claimed the occurrence.
    func attach(
        _ occurrence: HostedElementOccurrence,
        claimant: ObjectIdentifier,
        factory: AdaptyHostedFactory,
        context: AdaptyUICustomElementContext,
        hostWidth: CGFloat?
    ) -> HostedSlotAttachment {
        if let existing = store.attachments[occurrence] {
            if existing.surrenderReason == nil, existing.claimant == claimant {
                existing.hostWidth = hostWidth
                existing.deliver(context)
                return existing
            }
            // Surrendered and not ended yet, or claimed by another composite now: the claimant
            // of the occurrence attaches afresh.
            end(existing)
        }
        let attachment = HostedSlotAttachment(
            occurrence: occurrence,
            claimant: claimant,
            registry: self,
            renderer: factory(),
            hostWidth: hostWidth,
            sendEnvironment: sendEnvironment,
            deadlineSchedule: deadlineSchedule
        )
        store.attachments[occurrence] = attachment
        attachment.deliver(context)
        return attachment
    }

    /// Ends every attachment (`disposed` once each). Not terminal: a slot mounted afterwards gets
    /// a fresh attachment; a slot still mounted keeps its ended one. For the cross-platform host's teardown.
    func release() {
        store.disposeAll()
    }

    /// No frame shows the attachment any more. A SwiftUI re-creation adopts it again within the
    /// same update, so the check waits one main-queue turn; still unshown, the occurrence is gone.
    func frameDidDismantle(_ attachment: HostedSlotAttachment) {
        DispatchQueue.main.async { [weak self, weak attachment] in
            guard let self, let attachment, !attachment.isDisposed, !attachment.isShown else { return }
            end(attachment)
        }
    }

    func end(_ attachment: HostedSlotAttachment) {
        if let occurrence = attachment.occurrence, store.attachments[occurrence] === attachment {
            store.attachments[occurrence] = nil
        }
        attachment.dispose()
    }

    /// `attachment` surrendered (already retired): its occurrence is latched to the next candidate,
    /// which the owner renders in its next update, and the attachment ends one main-queue turn later.
    func surrendered(_ attachment: HostedSlotAttachment, duringViewUpdate: Bool) {
        if let occurrence = attachment.occurrence, let claimant = attachment.claimant {
            latches[occurrence, default: []].insert(claimant)
            // Outside a SwiftUI update the next candidate renders in the same update as the
            // retirement; from inside one, publishing is not allowed and waits a turn.
            if duringViewUpdate {
                DispatchQueue.main.async { [weak self] in self?.onSurrenderLatched?() }
            } else {
                onSurrenderLatched?()
            }
        }
        // Posted: the renderer may be surrendering from inside one of its own callbacks.
        DispatchQueue.main.async { [weak self, weak attachment] in
            guard let self, let attachment else { return }
            end(attachment)
        }
    }
}

// MARK: - Attachment

/// SDK-owned mount point of one attach. The renderer lays out its child here. Clips on both axes
/// and gates the adopted subtree: drawing, touch, focus and accessibility only while the content is
/// shown, the attach is live and the slot is at least 1 px wide.
final class AdaptyUIHostedElementContainerView: UIView {
    /// The slot shows the content (first usable frame); set by the slot view.
    var isContentShown = false {
        didSet { if isContentShown != oldValue { updateGate() } }
    }

    /// The attach ended (retired, surrendered or disposed).
    var isEnded = false {
        didSet { if isEnded != oldValue { updateGate() } }
    }

    /// The element's effective enabled state; a disabled element draws but takes no input.
    var isEnabled = true {
        didSet { if isEnabled != oldValue { updateGate() } }
    }

    /// Content is drawn (shown, live, wide enough).
    private(set) var isGateOpen = true
    /// Touch, focus, keyboard and accessibility reach the subtree: the gate is open and the element is enabled.
    private(set) var isInputOpen = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        updateGate()
    }

    override var frame: CGRect {
        didSet { updateGate() }
    }

    override var bounds: CGRect {
        didSet { updateGate() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateGate()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateGate()
    }

    /// The mount point itself takes no touch: only the adopted subtree does. A disabled element
    /// consumes touches inside it so they do not reach views behind.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !isInputOpen { return isGateOpen && self.point(inside: point, with: event) ? self : nil }
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    private func updateGate() {
        let scale = max(window?.screen.scale ?? traitCollection.displayScale, 1)
        let open = isContentShown && !isEnded && bounds.width * scale >= 1 - 0.00001
        let inputOpen = open && isEnabled
        guard open != isGateOpen || inputOpen != isInputOpen else { return }
        isGateOpen = open
        isInputOpen = inputOpen
        // The subtree keeps its own flags; the mount point covers drawing, touch, focus and accessibility.
        isHidden = !open
        accessibilityElementsHidden = !inputOpen
        // Drawn but disabled: the container stays hit-testable and swallows touches (see hitTest).
        isUserInteractionEnabled = open
        if !inputOpen {
            // Not inside a view update or delivery: resigning first responder can re-enter layout.
            DispatchQueue.main.async { [weak self] in
                guard let self, !isInputOpen else { return }
                endEditing(true)
            }
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// One physical attach of a hosted element: never reused after disposal or `retire()`.
@MainActor
final class HostedSlotAttachment: AdaptySlotAttachment {
    /// `nil` for a standalone host (public witness of the composite).
    let occurrence: HostedElementOccurrence?
    /// The composite that claimed the occurrence; the surrender latch is keyed by it.
    let claimant: ObjectIdentifier?
    let container = AdaptyUIHostedElementContainerView()

    private weak var registry: AdaptyUIHostedElementRegistry?
    private var renderer: (any AdaptyHostedElementRenderer)?
    private var delivered: AdaptyUICustomElementContext.DeliveryKey?
    /// Latest context: the effective enabled state for sends and the source of their attribution.
    private var context: AdaptyUICustomElementContext?
    private var binding: Lease?

    /// Frame view currently showing the container.
    private weak var frameView: AdaptyUIHostedElementFrameView?
    /// Sizing of the slot view currently showing the container; Task 3b answers offers there.
    weak var sizing: AdaptyUIHostedSlotSizing?

    private(set) var isRetired = false
    private(set) var isDisposed = false
    var isEnded: Bool { isRetired || isDisposed }

    /// Set by `surrender`; the attach is retired with it.
    private(set) var surrenderReason: AdaptySlotFailure?

    /// Renderer callouts made from inside a SwiftUI update are running.
    private var viewUpdateCallouts = 0

    private let deadlineSchedule: HostedDeadlineSchedule?

    /// D4: ready at the first usable frame; the deadline surrenders a visible slot without one.
    private lazy var readiness = HostedSlotReadiness(schedule: deadlineSchedule) { [weak self] in
        self?.deadlineDidPass()
    }

    /// The first usable frame came; latched for the attach.
    var isReady: Bool { readiness.isReady }

    /// The visibility the renderer was last told, `nil` before `attached`.
    private(set) var visibility: AdaptySlotVisibility?
    /// The latest selected offer has width (a zero offer is a collapsed slot).
    private var offersWidth = true
    private var isVisibilityCheckScheduled = false

    /// Offer state, tokens and geometry of this attach (Rev 11 §4–5); they end with it.
    private(set) lazy var sizingModel = HostedSlotSizingModel(
        schedule: { HostedSizingFrameClock.shared.onNextFrame($0) },
        publish: { [weak self] in self?.publish($0) },
        invalidate: { [weak self] in self?.sizing?.invalidate() }
    )

    /// Flow view width in points, `nil` when unknown.
    var hostWidth: CGFloat? {
        get { sizingModel.hostWidth }
        set { sizingModel.setHostWidth(newValue) }
    }

    /// Last size measured through the live lease; cleared when a child binds or releases.
    var frame: CGSize? { sizingModel.frame }

    var isShown: Bool { frameView != nil }

    private let sendEnvironment: HostedSendEnvironment

    /// The one send queue of this attach (Rev 8 §7, D3).
    private lazy var sendQueue = HostedSendQueue(
        environment: sendEnvironment,
        gate: { [weak self] in self?.sendGate ?? .ended },
        dispatch: { [weak self] payload in self?.dispatchToScript(payload) ?? .detached }
    )

    var pendingSendCount: Int { sendQueue.pendingCount }

    /// No `deadlineSchedule`, no readiness deadline (a standalone host).
    init(
        occurrence: HostedElementOccurrence?,
        claimant: ObjectIdentifier? = nil,
        registry: AdaptyUIHostedElementRegistry?,
        renderer: any AdaptyHostedElementRenderer,
        hostWidth: CGFloat?,
        sendEnvironment: HostedSendEnvironment = .live,
        deadlineSchedule: HostedDeadlineSchedule? = nil
    ) {
        self.occurrence = occurrence
        self.claimant = claimant
        self.registry = registry
        self.renderer = renderer
        self.sendEnvironment = sendEnvironment
        self.deadlineSchedule = deadlineSchedule
        sizingModel.setHostWidth(hostWidth)
    }

    /// The first call delivers `attached`, later calls `update` when the context changed. Runs
    /// inside SwiftUI updates.
    func deliver(_ context: AdaptyUICustomElementContext) {
        guard !isEnded, let renderer else { return }
        self.context = context
        container.isEnabled = context.isEnabled
        let key = context.deliveryKey
        guard key != delivered else { return }
        let isFirst = delivered == nil
        delivered = key
        viewUpdateCallouts += 1
        defer { viewUpdateCallouts -= 1 }
        if isFirst {
            // Before any layout this is normally not visible; the derived value follows after layout.
            let visibility = currentVisibility()
            self.visibility = visibility
            renderer.attached(self, context: context, visibility: visibility)
            if visibility.visible { readiness.onVisible() }
            // Offers come after `attached`.
            sizingModel.markReady()
        } else {
            renderer.update(context: context)
        }
        // The effective enabled state may have changed.
        scheduleVisibilityCheck()
    }

    /// Layout inputs of the slot view showing the attachment; a change renews the offer token.
    func setLayoutInputs(direction: LayoutDirection, scale: CGFloat, widthSource: AdaptySlotWidthSource) {
        guard !isEnded else { return }
        sizingModel.setLayoutInputs(direction: direction, scale: scale, widthSource: widthSource)
    }

    /// Placement of the slot layout: the proposal is the target width (Rev 11 §4.3).
    @available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
    func select(_ proposal: ProposedViewSize) {
        guard !isEnded else { return }
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        sizingModel.select(width: width, height: proposal.height.flatMap { $0.isFinite ? $0 : nil })
        offersWidth = width.map { $0 * sizingModel.displayScale >= 1 - 0.00001 } ?? true
        // The placement may have moved or collapsed the slot: re-derived after this layout.
        scheduleVisibilityCheck()
    }

    /// Rule 4 of Rev 11; reads the model only.
    @available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
    func answer(_ proposal: ProposedViewSize) -> CGSize {
        sizingModel.answer(proposal)
    }

    private func publish(_ offer: AdaptySlotOffer) {
        guard !isEnded, let renderer else { return }
        renderer.offer(offer)
    }

    /// Moves the container into `frameView`; a frame view showing it before keeps nothing.
    func show(in frameView: AdaptyUIHostedElementFrameView, sizing newSizing: AdaptyUIHostedSlotSizing? = nil) {
        let displaced = self.frameView.flatMap { $0 === frameView ? nil : $0 }
        let displacedSizing = sizing
        self.frameView = frameView
        frameView.adopt(self)
        newSizing?.isContested = false
        if let displaced, displaced.attachment === self {
            displaced.yield(self)
            if let displacedSizing, displacedSizing !== newSizing {
                // Another live node of the occurrence (a second one, or an outgoing view in a removal
                // transition): exactly one frame owns the attachment, this one waits with its fallback.
                displacedSizing.attachment = nil
                displacedSizing.isContested = true
                // Warn only for a node that is still a contender after this turn.
                DispatchQueue.main.async { [weak self, weak displaced] in
                    guard let self, let displaced, displaced.waitingOn === self, !isDisposed else { return }
                    Log.ui.warn("custom element \(label) is shown by two nodes, the earlier one shows its fallback until it can take over")
                }
                displaced.waitingOn = self
                waiters.removeAll { $0.frame == nil || $0.frame === displaced }
                waiters.append(Waiter(frame: displaced, sizing: displacedSizing))
            }
        }
        // A re-adoption with an unchanged context delivers no `update`: visibility is re-derived here.
        scheduleVisibilityCheck()
    }

    private struct Waiter {
        weak var frame: AdaptyUIHostedElementFrameView?
        weak var sizing: AdaptyUIHostedSlotSizing?
    }

    /// Frames of other live nodes of the occurrence, waiting for the owner to leave.
    private var waiters: [Waiter] = []

    func removeWaiter(_ frame: AdaptyUIHostedElementFrameView) {
        waiters.removeAll { $0.frame == nil || $0.frame === frame }
    }

    /// The owner left: the latest waiting node takes the attachment over. Its update re-applies its inputs.
    private func promoteWaiter() -> Bool {
        while let waiter = waiters.popLast() {
            guard let frame = waiter.frame, let slot = waiter.sizing else { continue }
            frame.waitingOn = nil
            self.frameView = frame
            frame.adopt(self)
            sizing = slot
            slot.isContested = false
            slot.attachment = self
            scheduleVisibilityCheck()
            return true
        }
        return false
    }

    func frameDidDismantle(_ frameView: AdaptyUIHostedElementFrameView) {
        guard self.frameView === frameView else { return }
        self.frameView = nil
        if !isDisposed, !isRetired, promoteWaiter() { return }
        scheduleVisibilityCheck()
        if let registry {
            registry.frameDidDismantle(self)
        } else if occurrence == nil {
            dispose()
        }
    }

    /// The attach ends: state first, then the renderer is told, exactly once.
    func dispose() {
        guard !isDisposed else { return }
        isDisposed = true
        readiness.end()
        container.isEnded = true
        revokeBinding(removeChild: true)
        sizingModel.end()
        let renderer = renderer
        self.renderer = nil
        renderer?.disposed()
        // After the transition: a completion sees the ended attachment.
        sendQueue.failAll()
    }

    // MARK: AdaptySlotAttachment

    func beginBinding(child: UIView) -> (any AdaptySlotBinding)? {
        guard !isEnded else { return nil }
        // Replacement: the old lease is revoked before the new child binds.
        if let old = binding { revokeBinding(removeChild: old.child !== child) }
        sizingModel.clearFrame()
        let lease = Lease(attachment: self, child: child)
        binding = lease
        return lease
    }

    /// Settles `completion` exactly once: synchronously unless the send waits for a confirmed bind.
    func send(_ payload: [String: any Sendable], completion: @escaping @MainActor (AdaptySlotSendResult) -> Void) {
        sendQueue.send(payload, completion: completion)
    }

    /// Retires the attach and latches its occurrence to the next candidate (D1): the ordinary
    /// resolver when it serves the type, else the authored fallback. No-op once ended. Input is off
    /// and the occurrence latched before pending sends settle `detached`.
    func surrender(_ reason: AdaptySlotFailure) {
        guard !isEnded else { return }
        Log.ui.warn("custom element \(label) surrendered (\(reason.rawValue))")
        surrenderReason = reason
        end()
        registry?.surrendered(self, duringViewUpdate: viewUpdateCallouts > 0)
        sendQueue.failAll()
    }

    func retire() {
        guard !isEnded else { return }
        end()
        sendQueue.failAll()
    }

    private func end() {
        isRetired = true
        readiness.end()
        container.isEnded = true
        revokeBinding(removeChild: true)
        sizingModel.end()
    }

    private func deadlineDidPass() {
        Log.ui.warn("custom element \(label) has no usable frame \(HostedSlotReadiness.deadlineMillis) ms after it became visible")
        surrender(.rendererUnavailable)
    }

    // MARK: Readiness and visibility

    /// The first usable frame: a sample at least 1 px wide from the live, confirmed-mounted lease.
    /// A zero height counts (answered 1 high); a zero width is a collapsed or empty render.
    private func checkReady() {
        guard !isEnded, let binding, binding.isMounted, sizingModel.hasUsableFrame else { return }
        guard readiness.markReady() else { return }
        Log.ui.verbose("custom element \(label) first usable frame")
        // The slot swaps the fallback for the content in its next update, input and accessibility included.
        sizing?.invalidate()
    }

    /// Visible: presented, with a positive clipped area and a non-zero offered width. Interactive
    /// also needs the effective enabled state. A collapsed slot is neither.
    private func currentVisibility() -> AdaptySlotVisibility {
        let visible = !isEnded && context != nil && offersWidth && (frameView?.hasVisibleSlotArea ?? false)
        return AdaptySlotVisibility(visible: visible, interactive: visible && context?.isEnabled == true)
    }

    /// Visibility is derived on the next display frame, after layout, like offers.
    func scheduleVisibilityCheck() {
        guard !isEnded, delivered != nil, !isVisibilityCheckScheduled else { return }
        isVisibilityCheckScheduled = true
        HostedSizingFrameClock.shared.onNextFrame { [weak self] in
            guard let self else { return }
            isVisibilityCheckScheduled = false
            flushVisibility()
        }
    }

    private func flushVisibility() {
        guard !isEnded, let renderer else { return }
        let visibility = currentVisibility()
        guard visibility != self.visibility else { return }
        self.visibility = visibility
        renderer.visibilityChanged(visibility)
        if visibility.visible { readiness.onVisible() }
    }

    // MARK: Send

    /// Disabled is checked before the bind (D3): a disabled element's send is rejected, not held.
    private var sendGate: HostedSendGate {
        if isEnded { return .ended }
        guard let context else { return .unbound }
        if !context.isEnabled { return .disabled }
        guard let binding, binding.isMounted else { return .unbound }
        return .ready
    }

    private func dispatchToScript(_ payload: [String: any Sendable]) -> AdaptySlotSendResult {
        guard let context else { return .unavailable }
        return sendEnvironment.dispatch(context, payload)
    }

    // MARK: Lease

    private var label: String {
        occurrence.map { "\($0.customType):\($0.customId)" } ?? "standalone"
    }

    private func revokeBinding(removeChild: Bool) {
        guard let old = binding else { return }
        binding = nil
        old.isLive = false
        // A child the renderer has moved elsewhere meanwhile is left alone.
        if removeChild, old.child.superview === container { old.child.removeFromSuperview() }
    }

    fileprivate func leaseDidMount(_ lease: Lease) {
        guard binding === lease, !isEnded else { return }
        checkReady()
        sendQueue.drain()
    }

    fileprivate func leaseDidRelease(_ lease: Lease) {
        guard binding === lease else { return }
        binding = nil
        sizingModel.clearFrame()
    }

    fileprivate func lease(_ lease: Lease, measured size: CGSize, token: Int64, serial: Int64) {
        guard binding === lease, !isEnded else { return }
        sizingModel.applySample(serial: serial, size: size, token: token)
        checkReady()
    }

    /// Holds the attachment weakly: a lease keeps no presentation alive.
    fileprivate final class Lease: AdaptySlotBinding {
        private weak var attachment: HostedSlotAttachment?
        let mountPoint: UIView
        let child: UIView
        var isLive = true
        private(set) var isMounted = false
        /// Order of receipt of this lease's samples.
        private var sampleSerial: Int64 = 0

        init(attachment: HostedSlotAttachment, child: UIView) {
            self.attachment = attachment
            mountPoint = attachment.container
            self.child = child
        }

        func didMount() {
            guard isLive, !isMounted, let attachment else { return }
            guard child.superview === mountPoint else {
                Log.ui.verbose("custom element \(attachment.label) didMount without the child in the mount point, ignored")
                return
            }
            isMounted = true
            attachment.leaseDidMount(self)
        }

        /// A sample of the live lease updates the frame unless its token is older than the newest applied
        /// one; only a token in the offer window can confirm the ideal width (Rev 11 §5.3).
        func submitMeasuredSize(_ points: CGSize, forOffer token: Int64) {
            guard isLive,
                  points.width.isFinite, points.height.isFinite,
                  points.width >= 0, points.height >= 0
            else { return }
            sampleSerial += 1
            attachment?.lease(self, measured: points, token: token, serial: sampleSerial)
        }

        func releaseBinding() {
            guard isLive else { return }
            isLive = false
            attachment?.leaseDidRelease(self)
        }
    }
}

// MARK: - Sizing (Rev 11 §4–5)

enum HostedSizingExperiments {
    /// Off by default (Rev 11, Task 10f): a sample of the live lease updates the frame unless its token
    /// is older than the newest applied one. On, only samples for the latest published token are accepted.
    @MainActor static var strictTokenAcceptance = false
}

/// One-shot display-frame callbacks shared by all hosted slots.
@MainActor
final class HostedSizingFrameClock: NSObject {
    static let shared = HostedSizingFrameClock()
    private var link: CADisplayLink?
    private var callbacks: [@MainActor () -> Void] = []

    func onNextFrame(_ callback: @escaping @MainActor () -> Void) {
        callbacks.append(callback)
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        self.link = link
        link.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ sender: CADisplayLink) {
        sender.invalidate()
        link = nil
        let batch = callbacks
        callbacks = []
        batch.forEach { $0() }
    }
}

/// Sizing authority of one hosted attach, in points compared as physical pixels. `schedule` runs a
/// block on the next display frame, `publish` hands an offer to the renderer, `invalidate`
/// re-runs the slot layout outside the current pass.
///
/// Selections come from the placement of the slot layout only; they change the model and never
/// call out. Offers are published from the scheduled flush, at most one per frame, and only when
/// the published inputs changed after quantization.
@MainActor
final class HostedSlotSizingModel {
    /// Offer state of one attach (Rev 11 §4.2).
    enum OfferState {
        /// No selection since this attach: no offer.
        case unknown
        /// Every selection since this attach offered zero width.
        case bootstrap
        /// A positive finite or an unbounded offer was selected.
        case selected
    }

    /// One published offer, kept in the window.
    struct OfferRecord: Equatable {
        let token: Int64
        let kind: AdaptySlotOfferKind
        let maxWidthPixels: CGFloat?
    }

    /// Published offers kept to name the offer a sample was rendered with (Rev 11 §5.3).
    static let windowLimit = 16

    private struct Selection {
        let width: CGFloat?
        let height: CGFloat?
    }

    /// What a publication compares; the proposed height is diagnostic and never publishes by itself.
    private struct PublishedInputs: Equatable {
        let kind: AdaptySlotOfferKind
        let maxWidthPixels: CGFloat?
        let scale: CGFloat
        let widthSource: AdaptySlotWidthSource
        let direction: LayoutDirection
    }

    private let schedule: @MainActor (@escaping @MainActor () -> Void) -> Void
    private let publish: @MainActor (AdaptySlotOffer) -> Void
    private let invalidate: @MainActor () -> Void

    private(set) var state = OfferState.unknown
    /// Latest raw offer in points; `nil` = unbounded or none.
    private var rawOffer: CGFloat?
    private var proposedHeight: CGFloat?
    /// Latest selection of an attach still unknown while the host width is unknown or zero.
    private var pendingSelection: Selection?

    /// Flow view width in points, `nil` when unknown.
    private(set) var hostWidth: CGFloat?
    private var direction = LayoutDirection.leftToRight
    private var scale: CGFloat = 1

    /// Display scale of the slot view, at least 1.
    var displayScale: CGFloat { scale }
    private var widthSource = AdaptySlotWidthSource.unknown

    private var publishedInputs: PublishedInputs?
    private var nextToken: Int64 = 1
    private(set) var offerWindow: [OfferRecord] = []
    /// The last published offer, `nil` while unknown.
    private(set) var currentOffer: AdaptySlotOffer?

    private var isDirty = false
    private var isFlushScheduled = false
    /// Offers wait for `attached`.
    private var isReady = false
    private var isEnded = false

    /// `F`: last accepted size of the current binding; `nil` before its first sample.
    private(set) var frame: CGSize?
    /// `I`: last frame width confirmed by a token of an unbounded or bootstrap offer.
    private(set) var idealWidth: CGFloat?
    /// Serial of the last applied sample of the current binding.
    private var lastSerial: Int64 = 0
    /// Newest offer token applied in the current binding; a lower token is a late sample (Task 10f).
    private var appliedToken: Int64?
    /// Offer named by the token of the last applied sample; `nil` outside the window.
    private(set) var lastSampleOffer: OfferRecord?

    init(
        schedule: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void,
        publish: @escaping @MainActor (AdaptySlotOffer) -> Void,
        invalidate: @escaping @MainActor () -> Void
    ) {
        self.schedule = schedule
        self.publish = publish
        self.invalidate = invalidate
    }

    // MARK: Offer

    /// From the placement of the slot layout: width in points, `nil` = unbounded.
    func select(width: CGFloat?, height: CGFloat?) {
        guard !isEnded else { return }
        let selection = Selection(width: width, height: height)
        // A fresh attach stays unknown until the host width is positive; its latest selection waits.
        if state == .unknown, hostPixels == nil {
            pendingSelection = selection
            markDirty()
            return
        }
        pendingSelection = nil
        if apply(selection) { markDirty() }
    }

    /// A change re-runs the layout once (host ceiling of rule 4) and marks a published state dirty.
    func setHostWidth(_ width: CGFloat?) {
        guard !isEnded, width != hostWidth else { return }
        hostWidth = width
        invalidate()
        if state != .unknown || pendingSelection != nil { markDirty() }
    }

    func setLayoutInputs(direction: LayoutDirection, scale: CGFloat, widthSource: AdaptySlotWidthSource) {
        guard !isEnded else { return }
        let scale = max(1, scale)
        guard direction != self.direction || scale != self.scale || widthSource != self.widthSource else { return }
        if scale != self.scale { invalidate() }
        self.direction = direction
        self.scale = scale
        self.widthSource = widthSource
        markDirty()
    }

    /// `attached` was delivered: offers may follow.
    func markReady() {
        guard !isReady, !isEnded else { return }
        isReady = true
        if isDirty { scheduleFlush() }
    }

    func end() {
        isEnded = true
        pendingSelection = nil
        frame = nil
        idealWidth = nil
        lastSampleOffer = nil
        offerWindow.removeAll()
    }

    /// Publishes the pending state when it differs from the published one.
    func flush() {
        guard isDirty, !isEnded, isReady else { return }
        // Width-zero hold: changes accumulate until the host width is positive.
        guard let hostPixels else { return }
        if let pending = pendingSelection {
            pendingSelection = nil
            apply(pending)
        }
        isDirty = false
        guard state != .unknown else { return }
        let kind: AdaptySlotOfferKind = switch state {
        case .bootstrap: .bootstrap
        default: rawOffer == nil ? .unbounded : .bounded
        }
        // Rule 1: min(raw offer, host width) in physical pixels; no numeric max otherwise.
        let limit = kind == .bounded ? rawOffer.map { min(pixels($0), hostPixels) } : nil
        let inputs = PublishedInputs(kind: kind, maxWidthPixels: limit, scale: scale, widthSource: widthSource, direction: direction)
        guard inputs != publishedInputs else { return }
        publishedInputs = inputs
        let offer = AdaptySlotOffer(
            token: nextToken,
            kind: kind,
            maxWidthPoints: limit.map { $0 / scale },
            displayScale: scale,
            proposedHeightPoints: proposedHeight,
            widthSource: widthSource,
            direction: direction
        )
        nextToken += 1
        currentOffer = offer
        offerWindow.append(OfferRecord(token: offer.token, kind: kind, maxWidthPixels: limit))
        if offerWindow.count > Self.windowLimit { offerWindow.removeFirst() }
        publish(offer)
    }

    /// Host width in physical pixels, rounded down; `nil` while unknown or zero.
    private var hostPixels: CGFloat? {
        guard let hostWidth, hostWidth.isFinite else { return nil }
        let pixels = (hostWidth * scale).rounded(.down)
        return pixels > 0 ? pixels : nil
    }

    private func pixels(_ points: CGFloat) -> CGFloat {
        (points * scale).rounded()
    }

    /// True when the state or the raw offer changed.
    @discardableResult
    private func apply(_ selection: Selection) -> Bool {
        let previousState = state
        let previousRaw = rawOffer
        // A zero offer (below one physical pixel) only bootstraps an unknown attach.
        if let width = selection.width, width * scale < 1 - 0.00001 {
            guard state == .unknown else { return false }
            state = .bootstrap
            rawOffer = nil
        } else {
            state = .selected
            rawOffer = selection.width
        }
        proposedHeight = selection.height
        return previousState != state || previousRaw != rawOffer
    }

    private func markDirty() {
        isDirty = true
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard !isFlushScheduled, isReady, !isEnded else { return }
        isFlushScheduled = true
        schedule { [weak self] in
            guard let self else { return }
            isFlushScheduled = false
            flush()
        }
    }

    // MARK: Frame

    /// `F` is at least one physical pixel wide.
    var hasUsableFrame: Bool {
        frame.map { pixels($0.width) >= 1 } ?? false
    }

    /// A new binding or a release: the answer is 0 × 1 until a sample arrives.
    func clearFrame() {
        let hadGeometry = frame != nil || idealWidth != nil
        frame = nil
        idealWidth = nil
        lastSampleOffer = nil
        lastSerial = 0
        appliedToken = nil
        if hadGeometry { invalidate() }
    }

    /// A sample of the live lease; `serial` increases per binding. True when `F` or `I` changed,
    /// in physical pixels (a provenance-only change re-runs nothing).
    @discardableResult
    func applySample(serial: Int64, size: CGSize, token: Int64) -> Bool {
        guard !isEnded, serial > lastSerial,
              size.width.isFinite, size.height.isFinite, size.width >= 0, size.height >= 0
        else { return false }
        // A token never issued is a renderer bug: it must not become the applied token.
        guard token < nextToken else {
            Log.ui.verbose("custom element sample for token \(token) rejected, the newest issued token is \(nextToken - 1)")
            return false
        }
        if HostedSizingExperiments.strictTokenAcceptance, token != currentOffer?.token { return false }
        // Monotonic token acceptance: a late sample for an older offer never overwrites the frame.
        if let appliedToken, token < appliedToken {
            Log.ui.verbose("custom element sample for token \(token) rejected, token \(appliedToken) already applied")
            return false
        }
        appliedToken = token
        lastSerial = serial
        let record = offerWindow.last { $0.token == token }
        lastSampleOffer = record
        let confirmsIdeal = record.map { $0.kind != .bounded } ?? false
        let ideal = confirmsIdeal ? size.width : idealWidth
        let frameChanged = frame.map { pixels($0.width) != pixels(size.width) || pixels($0.height) != pixels(size.height) } ?? true
        let idealChanged = ideal.map(pixels) != idealWidth.map(pixels)
        guard frameChanged || idealChanged else { return false }
        if frameChanged { frame = size }
        idealWidth = ideal
        invalidate()
        return true
    }

    /// Rule 4: a finite `p` answers `min(F, p, host ceiling)`, `nil` or infinite `I ?? F ?? 0`;
    /// the height is the frame height, at least 1; 0 × 1 without a frame.
    @available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
    func answer(_ proposal: ProposedViewSize) -> CGSize {
        guard let frame else { return CGSize(width: 0, height: 1) }
        let height = max(frame.height, 1)
        guard let width = proposal.width, width.isFinite else {
            return CGSize(width: idealWidth ?? frame.width, height: height)
        }
        return CGSize(width: min(frame.width, width, hostCeiling(forProposal: width)), height: height)
    }

    /// The known, positive host width in the pixel policy of rule 1; otherwise the proposal.
    private func hostCeiling(forProposal width: CGFloat) -> CGFloat {
        let proposed = pixels(width)
        return (hostPixels.map { min(proposed, $0) } ?? proposed) / scale
    }
}

// MARK: - SwiftUI

/// Layout seam of one slot view. Offer state and geometry belong to the attachment, so a slot
/// view that shows another attachment carries nothing over.
@MainActor
final class AdaptyUIHostedSlotSizing: ObservableObject {
    @Published private(set) var generation = 0
    /// Another slot view of the same occurrence owns the attachment: this one shows its fallback.
    /// Not published: it is written inside view updates; the re-run is queued by `invalidate()`.
    var isContested = false {
        didSet { if isContested != oldValue { invalidate() } }
    }
    /// A new attachment (attach or re-adoption) re-runs the layout (Rev 11 §4.2).
    weak var attachment: HostedSlotAttachment? {
        didSet { if attachment !== oldValue { invalidate() } }
    }

    private var invalidationQueued = false

    /// Re-runs the slot layout on the next main-queue turn, outside any layout pass.
    func invalidate() {
        guard !invalidationQueued else { return }
        invalidationQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            invalidationQueued = false
            generation += 1
        }
    }

    @available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
    func answer(_ proposal: ProposedViewSize) -> CGSize {
        attachment?.answer(proposal) ?? CGSize(width: 0, height: 1)
    }

    /// Only the slot view the attachment is shown in selects.
    @available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
    func place(_ proposal: ProposedViewSize) {
        guard let attachment, attachment.sizing === self else { return }
        attachment.select(proposal)
    }
}

/// UIView SwiftUI owns for one representable; shows the attachment's container while it has it.
final class AdaptyUIHostedElementFrameView: UIView {
    private(set) var attachment: HostedSlotAttachment?
    private var scrollObservations: [NSKeyValueObservation] = []

    override func didMoveToWindow() {
        super.didMoveToWindow()
        observeScrolling()
        attachment?.scheduleVisibilityCheck()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        attachment?.scheduleVisibilityCheck()
    }

    /// Takes no touch itself: an authored fallback drawn over it keeps its input.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    /// Scrolling an ancestor moves the slot without a layout of its own.
    private func observeScrolling() {
        scrollObservations = []
        guard window != nil else { return }
        var current = superview
        while let view = current {
            if let scrollView = view as? UIScrollView {
                scrollObservations.append(scrollView.observe(\.contentOffset, options: []) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.attachment?.scheduleVisibilityCheck() }
                })
            }
            current = view.superview
        }
    }

    /// The attachment this frame waits for as a contested node.
    fileprivate(set) weak var waitingOn: HostedSlotAttachment?

    /// The attachment goes to another frame: nothing is removed from it, the new owner re-adds the container.
    fileprivate func yield(_ attachment: HostedSlotAttachment) {
        guard self.attachment === attachment else { return }
        self.attachment = nil
    }

    fileprivate func adopt(_ attachment: HostedSlotAttachment) {
        self.attachment = attachment
        let container = attachment.container
        container.frame = bounds
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(container)
    }

    /// A newer frame may have adopted the container meanwhile: only our own subview is removed.
    @MainActor
    func dismantle() {
        waitingOn?.removeWaiter(self)
        waitingOn = nil
        guard let attachment else { return }
        self.attachment = nil
        if attachment.container.superview === self { attachment.container.removeFromSuperview() }
        attachment.frameDidDismantle(self)
    }
}

/// Where a slot's attachment comes from.
enum AdaptyUIHostedSlotSource {
    /// A UIBuilder occurrence: the registry keeps the attachment across view re-creation.
    /// `claimant` is the composite that claimed it (the surrender latch key).
    case occurrence(AdaptyUIHostedElementRegistry, HostedElementOccurrence, claimant: ObjectIdentifier)
    /// The composite's public witness: the attachment lives as long as the view.
    case standalone
}

/// Renders a hosted custom element. The renderer is created on physical attach only.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIHostedElementSlot: View {
    let source: AdaptyUIHostedSlotSource
    let factory: AdaptyHostedFactory
    let context: AdaptyUICustomElementContext
    let hostWidth: CGFloat?
    var widthSource: AdaptySlotWidthSource = .unknown
    /// Authored fallback shown until the first usable frame (D4); without one the slot is a
    /// reservation that draws and exposes nothing.
    var fallback: AnyView?

    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.displayScale) private var displayScale
    @StateObject private var sizing = AdaptyUIHostedSlotSizing()

    var body: some View {
        // Exactly one usable subtree: the fallback, or the content once ready. Both change in the
        // same update, so input and accessibility change hands at once.
        let contentShown = isContentShown
        let showsFallback = !contentShown && fallback != nil
        AdaptyUIHostedSlotLayout(sizing: sizing, generation: sizing.generation, showsFallback: showsFallback) {
            AdaptyUIHostedElementRepresentable(
                source: source,
                factory: factory,
                elementContext: context,
                hostWidth: hostWidth,
                layoutInputs: .init(direction: layoutDirection, scale: displayScale, widthSource: widthSource),
                contentShown: contentShown,
                sizing: sizing
            )
            if showsFallback, let fallback { fallback }
        }
    }

    /// The attachment showed its first usable frame and did not surrender. Before this view adopts
    /// it the registry is asked, so a ready attachment adopted again composes no fallback.
    private var isContentShown: Bool {
        if sizing.isContested { return false }
        if let attachment = sizing.attachment {
            return attachment.isReady && attachment.surrenderReason == nil
        }
        if case let .occurrence(registry, occurrence, _) = source, let attachment = registry.peek(occurrence) {
            return attachment.isReady && attachment.surrenderReason == nil
        }
        return false
    }
}

/// What a slot view gives the offer besides the width.
private struct AdaptyUIHostedLayoutInputs {
    let direction: LayoutDirection
    let scale: CGFloat
    let widthSource: AdaptySlotWidthSource
}

/// Answers sizing queries from the model (no side effects) and selects the offer in placement
/// only (Rev 11 rules 4–5, §4.3). SwiftUI runs layout on the main thread.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
private struct AdaptyUIHostedSlotLayout: Layout {
    let sizing: AdaptyUIHostedSlotSizing
    /// Re-runs the layout when the sizing state changes.
    let generation: Int
    /// Before the first usable frame the authored fallback (second subview) sizes the slot exactly
    /// as it would alone, so a surrender to it moves nothing.
    let showsFallback: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        if showsFallback, subviews.count > 1 { return subviews[1].sizeThatFits(proposal) }
        return MainActor.assumeIsolated { sizing.answer(proposal) }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        MainActor.assumeIsolated { sizing.place(proposal) }
        subviews.first?.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
        if showsFallback, subviews.count > 1 {
            // As the slot's parent places it alone: the same proposal at the same origin.
            subviews[1].place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
        }
    }

    func spacing(subviews: Subviews, cache _: inout ()) -> ViewSpacing {
        if showsFallback, subviews.count > 1 { return subviews[1].spacing }
        return subviews.first?.spacing ?? ViewSpacing()
    }
}

@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
private struct AdaptyUIHostedElementRepresentable: UIViewRepresentable {
    let source: AdaptyUIHostedSlotSource
    let factory: AdaptyHostedFactory
    let elementContext: AdaptyUICustomElementContext
    let hostWidth: CGFloat?
    let layoutInputs: AdaptyUIHostedLayoutInputs
    /// Opens the container's gate; changes in the same update as the fallback.
    let contentShown: Bool
    let sizing: AdaptyUIHostedSlotSizing

    func makeUIView(context _: Context) -> AdaptyUIHostedElementFrameView {
        let frameView = AdaptyUIHostedElementFrameView()
        attach(into: frameView)
        return frameView
    }

    func updateUIView(_ frameView: AdaptyUIHostedElementFrameView, context _: Context) {
        // Another occurrence at this position (the slot is keyed by occurrence, so this is a
        // guard): the old one is let go and this one attaches; contexts never cross.
        // A waiting node stays unserved until the owner leaves; no re-attach on parent updates.
        if case let .occurrence(_, occurrence, _) = source, frameView.waitingOn?.occurrence == occurrence { return }
        if case let .occurrence(_, occurrence, claimant) = source,
           frameView.attachment?.occurrence != occurrence || frameView.attachment?.claimant != claimant {
            frameView.dismantle()
            attach(into: frameView)
            return
        }
        guard let attachment = frameView.attachment else { return }
        attachment.container.isContentShown = contentShown
        attachment.hostWidth = hostWidth
        apply(layoutInputs, to: attachment)
        attachment.deliver(elementContext)
    }

    private func apply(_ inputs: AdaptyUIHostedLayoutInputs, to attachment: HostedSlotAttachment) {
        attachment.setLayoutInputs(direction: inputs.direction, scale: inputs.scale, widthSource: inputs.widthSource)
    }

    private func attach(into frameView: AdaptyUIHostedElementFrameView) {
        let attachment = switch source {
        case let .occurrence(registry, occurrence, claimant):
            registry.attach(occurrence, claimant: claimant, factory: factory, context: elementContext, hostWidth: hostWidth)
        case .standalone:
            HostedSlotAttachment(occurrence: nil, registry: nil, renderer: factory(), hostWidth: hostWidth)
        }
        // A standalone attachment is new here: this delivers `attached`.
        if case .standalone = source { attachment.deliver(elementContext) }
        attachment.container.isContentShown = contentShown
        apply(layoutInputs, to: attachment)
        attachment.show(in: frameView, sizing: sizing)
        attachment.sizing = sizing
        sizing.attachment = attachment
    }

    /// The frame view takes the allocation of the slot layout.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView _: AdaptyUIHostedElementFrameView, context _: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    static func dismantleUIView(_ frameView: AdaptyUIHostedElementFrameView, coordinator _: ()) {
        frameView.dismantle()
    }
}

#endif
