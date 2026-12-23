//
//  AdaptyUIHostedElementHost.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import SwiftUI
import UIKit

// Host of hosted custom elements: one renderer per attach, an SDK-owned slot container and the
// binding of one child to it. Inside a flow the attachment outlives transient view lifetime (window
// detach, SwiftUI re-creating the representable); it ends when it is retired or surrendered, when the
// occurrence leaves the rendered configuration, or when the owning view model is deallocated. An
// ended attachment leaves the registry and its renderer gets `disposed` once; a slot still on screen
// shows its fallback. A surrender latches the occurrence to its authored fallback for the flow's
// lifetime. A slot shows its content only from the first usable frame until the attachment ends.
//
// Two live nodes of one occurrence: the first one owns the attachment, a later one waits. SwiftUI makes
// the new view of a replaced element before the old one goes, so a wait is a duplicate only after:
// - the same update dismantles the old view: the waiting one takes over inside it;
// - a removal transition keeps the old view alive, but SwiftUI drops its preferences in the update that
//   removes it (`HostedSlotNodesKey`): the owner is leaving and yields at once;
// - neither happened by the next main-queue turn: a duplicate, it shows its fallback.

/// One occurrence of a custom element in a flow: a screen instance and the element in it.
/// Two elements with the same type and id in one screen instance share an occurrence.
struct HostedElementOccurrence: Hashable {
    /// `nil` in the navigator's own content, outside its screen holder.
    let screenInstanceId: String?
    /// Instance ids are unique only within a navigator.
    let navigatorId: String
    let customType: String
    let customId: String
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
            .modifier(HostedSlotNodesObserver())
    }
}

// MARK: - Live slot nodes

/// A slot view that is a part of the current view tree.
struct HostedSlotNode: Hashable, Sendable {
    let id: UUID
    private(set) weak var sizing: AdaptyUIHostedSlotSizing?

    @MainActor
    init(_ sizing: AdaptyUIHostedSlotSizing) {
        id = sizing.id
        self.sizing = sizing
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Slot views below the flow root. A view in a removal transition still lives but is no longer listed.
struct HostedSlotNodesKey: PreferenceKey {
    static let defaultValue: Set<HostedSlotNode> = []
    static func reduce(value: inout Set<HostedSlotNode>, nextValue: () -> Set<HostedSlotNode>) {
        value.formUnion(nextValue())
    }
}

/// Tells the slots which of their views are leaving. A view that was never listed is never leaving:
/// it keeps its slot until it is dismantled.
@MainActor
final class HostedSlotNodesTracker {
    private var listed: Set<HostedSlotNode> = []

    func update(_ nodes: Set<HostedSlotNode>) {
        let changed = listed.symmetricDifference(nodes).compactMap(\.sizing)
        listed = nodes
        // All flags first: a hand-over looks at every node of the slot.
        for sizing in changed { sizing.isLeaving = !nodes.contains(HostedSlotNode(sizing)) }
        for sizing in changed { (sizing.attachment ?? sizing.awaited)?.yieldIfOwnerIsLeaving() }
    }
}

private struct HostedSlotNodesObserver: ViewModifier {
    @State private var tracker = HostedSlotNodesTracker()

    func body(content: Content) -> some View {
        // Runs on the main thread inside the update that changed the tree.
        content.onPreferenceChange(HostedSlotNodesKey.self) { @Sendable [tracker] nodes in
            if Thread.isMainThread {
                MainActor.assumeIsolated { tracker.update(nodes) }
            } else {
                DispatchQueue.main.async { tracker.update(nodes) }
            }
        }
    }
}

// MARK: - Owning navigator

private struct AdaptyUICustomElementsNavigatorIdKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    /// Id of the navigator that renders the node, for the hosted occurrence only; `nil` outside one.
    var adaptyCustomElementsNavigatorId: String? {
        get { self[AdaptyUICustomElementsNavigatorIdKey.self] }
        set { self[AdaptyUICustomElementsNavigatorIdKey.self] = newValue }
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

    /// Script hand-off of the sends of attachments created from now on; a seam for tests.
    var dispatch: @MainActor (AdaptyUICustomElementContext, [String: any Sendable]) -> Bool = { $0.dispatchMessage($1) }

    /// An occurrence was latched to its fallback: the owner re-renders the custom elements.
    var onSurrenderLatched: (@MainActor () -> Void)?

    /// Surrendered occurrences. Kept for the flow's lifetime, across window detach.
    private var surrendered: Set<HostedElementOccurrence> = []

    deinit {
        let store = store
        if Thread.isMainThread {
            MainActor.assumeIsolated { store.disposeAll() }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { store.disposeAll() } }
        }
    }

    func isSurrendered(_ occurrence: HostedElementOccurrence) -> Bool {
        surrendered.contains(occurrence)
    }

    /// The attachment of `occurrence` without adopting it: a slot view asks before its frame exists.
    func peek(_ occurrence: HostedElementOccurrence) -> HostedSlotAttachment? {
        store.attachments[occurrence]
    }

    /// The live attachment of `occurrence`, adopted again, or a new one: the factory runs and the
    /// renderer gets `attached`. An ended one still waiting for its clean-up is not adopted. One that
    /// another node owns keeps the inputs of its owner.
    func attach(
        _ occurrence: HostedElementOccurrence,
        factory: AdaptyHostedFactory,
        context: AdaptyUICustomElementContext,
        hostWidth: CGFloat?
    ) -> HostedSlotAttachment {
        if let existing = store.attachments[occurrence], !existing.isEnded {
            if !existing.isOwned {
                existing.hostWidth = hostWidth
                existing.deliver(context)
            }
            return existing
        }
        let attachment = HostedSlotAttachment(
            occurrence: occurrence,
            registry: self,
            renderer: factory(),
            hostWidth: hostWidth
        )
        store.attachments[occurrence] = attachment
        attachment.deliver(context)
        return attachment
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
        if store.attachments[attachment.occurrence] === attachment {
            store.attachments[attachment.occurrence] = nil
        }
        attachment.dispose()
    }

    /// Ends a retired attachment one main-queue turn later: the renderer may be retiring it from
    /// inside one of its own callbacks. Held until then, since a newer one may take its place.
    func endLater(_ attachment: HostedSlotAttachment) {
        DispatchQueue.main.async { [weak self] in
            if let self {
                end(attachment)
            } else {
                attachment.dispose()
            }
        }
    }

    /// `attachment` surrendered (already retired): its occurrence is latched to the fallback, which
    /// the owner renders in its next update.
    func surrendered(_ attachment: HostedSlotAttachment, duringViewUpdate: Bool) {
        surrendered.insert(attachment.occurrence)
        // Outside a SwiftUI update the fallback renders in the same update as the retirement; from
        // inside one, publishing is not allowed and waits a turn.
        if duringViewUpdate {
            DispatchQueue.main.async { [weak self] in self?.onSurrenderLatched?() }
        } else {
            onSurrenderLatched?()
        }
    }
}

// MARK: - Attachment

/// SDK-owned slot of one attach. The bound child is laid out here. Clips on both axes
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

    /// The container itself takes no touch: only the adopted subtree does. A disabled element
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
        // The subtree keeps its own flags; the container covers drawing, touch, focus and accessibility.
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
    let occurrence: HostedElementOccurrence
    let container = AdaptyUIHostedElementContainerView()

    private weak var registry: AdaptyUIHostedElementRegistry?
    private var renderer: (any AdaptyHostedElementRenderer)?
    private var delivered: AdaptyUICustomElementContext.DeliveryKey?
    /// Latest context: the effective enabled state for sends and the source of their attribution.
    private var context: AdaptyUICustomElementContext?
    private var binding: Lease?
    private let dispatch: @MainActor (AdaptyUICustomElementContext, [String: any Sendable]) -> Bool

    /// Frame view currently showing the container.
    private weak var frameView: AdaptyUIHostedElementFrameView?
    /// Sizing of the slot view currently showing the container, re-run when the answer changes.
    weak var sizing: AdaptyUIHostedSlotSizing?

    private(set) var isRetired = false
    private(set) var isDisposed = false
    var isEnded: Bool { isRetired || isDisposed }

    /// Renderer callouts made from inside a SwiftUI update are running.
    private var viewUpdateCallouts = 0

    /// The first usable frame came; latched for the attach.
    private(set) var isReady = false

    /// Offer state, tokens and geometry of this attach (Rev 11 §4–5); they end with it.
    private(set) lazy var sizingModel = HostedSlotSizingModel(
        schedule: { HostedSizingFrameClock.shared.onNextFrame($0) },
        postTurn: { block in DispatchQueue.main.async { block() } },
        publish: { [weak self] in self?.publish($0) },
        invalidate: { [weak self] in self?.sizing?.invalidate() }
    )

    /// Flow view width in points, `nil` when unknown.
    var hostWidth: CGFloat? {
        get { sizingModel.hostWidth }
        set { sizingModel.setHostWidth(newValue) }
    }

    /// Last size measured through the live lease; cleared when a child binds or unbinds.
    var frame: CGSize? { sizingModel.frame }

    var isShown: Bool { frameView != nil }

    init(
        occurrence: HostedElementOccurrence,
        registry: AdaptyUIHostedElementRegistry,
        renderer: any AdaptyHostedElementRenderer,
        hostWidth: CGFloat?
    ) {
        self.occurrence = occurrence
        self.registry = registry
        self.renderer = renderer
        dispatch = registry.dispatch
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
            renderer.attached(self, context: context)
            // Offers come after `attached`.
            sizingModel.markReady()
        } else {
            renderer.update(context: context)
        }
    }

    /// Layout inputs of the slot view showing the attachment; a change renews the offer token.
    func setLayoutInputs(direction: LayoutDirection, scale: CGFloat) {
        guard !isEnded else { return }
        sizingModel.setLayoutInputs(direction: direction, scale: scale)
    }

    /// Placement of the slot layout: the proposal is the target width (Rev 11 §4.3).
    @available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
    func select(_ proposal: ProposedViewSize) {
        guard !isEnded else { return }
        sizingModel.select(width: proposal.width.flatMap { $0.isFinite ? $0 : nil })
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

    /// A frame that is not leaving shows the container: another one has to wait.
    var isOwned: Bool { frameView != nil && sizing?.isLeaving != true }

    /// Moves the container into `newFrame`, or makes it wait while another live frame owns the
    /// container. True when `newFrame` shows the container.
    @discardableResult
    func show(in newFrame: AdaptyUIHostedElementFrameView, sizing newSizing: AdaptyUIHostedSlotSizing? = nil) -> Bool {
        if let owner = frameView, owner !== newFrame {
            if isOwned {
                wait(newFrame, sizing: newSizing)
                return false
            }
            displaceOwner()
        }
        take(newFrame, sizing: newSizing)
        return true
    }

    private struct Waiter {
        weak var frame: AdaptyUIHostedElementFrameView?
        weak var sizing: AdaptyUIHostedSlotSizing?
    }

    /// Frames of other live nodes of the occurrence, in order of appearance.
    private var waiters: [Waiter] = []

    func removeWaiter(_ frame: AdaptyUIHostedElementFrameView) {
        waiters.removeAll { $0.frame == nil || $0.frame === frame }
    }

    private func take(_ frame: AdaptyUIHostedElementFrameView, sizing newSizing: AdaptyUIHostedSlotSizing?) {
        removeWaiter(frame)
        frame.waitingOn = nil
        frameView = frame
        frame.adopt(self)
        sizing = newSizing
        newSizing?.awaited = nil
        newSizing?.isContested = false
        newSizing?.attachment = self
    }

    private func wait(_ frame: AdaptyUIHostedElementFrameView, sizing: AdaptyUIHostedSlotSizing?) {
        removeWaiter(frame)
        waiters.append(Waiter(frame: frame, sizing: sizing))
        frame.waitingOn = self
        sizing?.awaited = self
        // Not a duplicate yet: the owner may be the view that this very update replaces.
        DispatchQueue.main.async { [weak self, weak frame, weak sizing] in
            guard let self, let frame, frame.waitingOn === self else { return }
            sizing?.isContested = true
            guard !isEnded, sizing?.isLeaving != true else { return }
            Log.ui.warn("custom element \(label) is shown by two nodes, the later one shows its fallback until the first one leaves")
        }
    }

    /// The leaving owner gives the container up and waits, since its removal may be reverted.
    private func displaceOwner() {
        guard let frame = frameView else { return }
        let oldSizing = sizing
        frame.yield(self)
        oldSizing?.attachment = nil
        oldSizing?.awaited = self
        oldSizing?.isContested = true
        frame.waitingOn = self
        waiters.append(Waiter(frame: frame, sizing: oldSizing))
    }

    /// A removal transition runs for the owner: the first node that stays takes over now.
    func yieldIfOwnerIsLeaving() {
        guard !isEnded, frameView != nil, !isOwned,
              let next = waiters.first(where: { $0.frame != nil && $0.sizing?.isLeaving == false }),
              let frame = next.frame
        else { return }
        displaceOwner()
        take(frame, sizing: next.sizing)
    }

    /// The owner left: the first waiting node takes over, one that stays before a leaving one. The
    /// invalidation of its slot re-applies its inputs and delivers its context.
    private func promoteWaiter() -> Bool {
        waiters.removeAll { $0.frame == nil || $0.sizing == nil }
        guard let next = waiters.first(where: { $0.sizing?.isLeaving == false }) ?? waiters.first,
              let frame = next.frame
        else { return false }
        take(frame, sizing: next.sizing)
        return true
    }

    func frameDidDismantle(_ frameView: AdaptyUIHostedElementFrameView) {
        guard self.frameView === frameView else { return }
        self.frameView = nil
        if !isDisposed, !isRetired, promoteWaiter() { return }
        registry?.frameDidDismantle(self)
    }

    /// The attach ends: state first, then the renderer is told, exactly once.
    func dispose() {
        guard !isDisposed else { return }
        isDisposed = true
        container.isEnded = true
        revokeBinding(removeChild: true)
        sizingModel.end()
        // A slot still on screen goes back to its fallback.
        sizing?.invalidate()
        let renderer = renderer
        self.renderer = nil
        renderer?.disposed()
    }

    // MARK: AdaptySlotAttachment

    func bind(child: UIView) -> (any AdaptySlotBinding)? {
        // A view that holds the slot cannot be inserted into it.
        guard !isEnded, !container.isDescendant(of: child) else { return nil }
        // Replacement: the old lease is revoked before the new child binds.
        if let old = binding { revokeBinding(removeChild: old.child !== child) }
        // Removing the old child runs its callbacks: they may have ended the attach or bound another one.
        guard !isEnded, binding == nil else { return nil }
        sizingModel.clearFrame()
        let lease = Lease(attachment: self, child: child)
        binding = lease
        container.addSubview(child)
        // The child's own callbacks may have moved it, bound another one or ended the attach.
        guard binding === lease, lease.isBound else {
            if binding === lease { revokeBinding(removeChild: false) }
            return nil
        }
        return lease
    }

    func send(_ payload: [String: any Sendable]) -> Bool {
        guard !isEnded, let context, context.isEnabled else { return false }
        return dispatch(context, payload)
    }

    /// Retires the attach and latches its occurrence to the authored fallback. No-op once ended.
    func surrender() {
        guard !isEnded else { return }
        Log.ui.warn("custom element \(label) surrendered")
        retire()
        registry?.surrendered(self, duringViewUpdate: viewUpdateCallouts > 0)
    }

    func retire() {
        guard !isEnded else { return }
        isRetired = true
        container.isEnded = true
        revokeBinding(removeChild: true)
        sizingModel.end()
        sizing?.invalidate()
        registry?.endLater(self)
    }

    // MARK: Readiness

    /// The first usable frame: a sample at least 1 px wide from the live lease, its child in the slot.
    /// A zero height counts (answered 1 high); a zero width is a collapsed or empty render.
    private func checkReady() {
        guard !isReady, !isEnded, let binding, binding.isBound, sizingModel.hasUsableFrame else { return }
        isReady = true
        Log.ui.verbose("custom element \(label) first usable frame")
        // The slot swaps the fallback for the content in its next update, input and accessibility included.
        sizing?.invalidate()
    }

    // MARK: Lease

    private var label: String {
        "\(occurrence.customType):\(occurrence.customId)"
    }

    private func revokeBinding(removeChild: Bool) {
        guard let old = binding else { return }
        binding = nil
        old.isLive = false
        let child = old.child
        // A child may hold its own binding: a revoked lease must not keep it.
        old.child = nil
        // A child the renderer has moved elsewhere meanwhile is left alone.
        if removeChild, let child, child.superview === container { child.removeFromSuperview() }
    }

    fileprivate func leaseDidUnbind(_ lease: Lease) {
        guard binding === lease else { return }
        revokeBinding(removeChild: true)
        // Removing the child may have bound another one, which may have sized the slot already.
        if binding == nil { sizingModel.clearFrame() }
    }

    fileprivate func lease(_ lease: Lease, measured size: CGSize, token: Int64, serial: Int64) {
        guard binding === lease, !isEnded else { return }
        sizingModel.applySample(serial: serial, size: size, token: token)
        checkReady()
    }

    /// Holds the attachment weakly: a lease keeps no presentation alive.
    fileprivate final class Lease: AdaptySlotBinding {
        private weak var attachment: HostedSlotAttachment?
        /// `nil` once the lease is revoked.
        var child: UIView?
        var isLive = true
        /// Order of receipt of this lease's samples.
        private var sampleSerial: Int64 = 0

        init(attachment: HostedSlotAttachment, child: UIView) {
            self.attachment = attachment
            self.child = child
        }

        var isBound: Bool {
            guard isLive, let attachment, let child else { return false }
            return child.superview === attachment.container
        }

        /// A sample of the live lease updates the frame unless its token is older than the newest applied
        /// one; only a token in the offer window can confirm the ideal width (Rev 11 §5.3).
        func submitMeasuredSize(_ points: CGSize, forOffer token: Int64) {
            guard isBound,
                  points.width.isFinite, points.height.isFinite,
                  points.width >= 0, points.height >= 0
            else { return }
            sampleSerial += 1
            attachment?.lease(self, measured: points, token: token, serial: sampleSerial)
        }

        func unbind() {
            guard isLive else { return }
            attachment?.leaseDidUnbind(self)
        }
    }
}

// MARK: - Sizing (Rev 11 §4–5)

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
/// block on the next display frame, `postTurn` on a main-queue turn after the current layout pass,
/// `publish` hands an offer to the renderer, `invalidate` re-runs the slot layout outside the
/// current pass.
///
/// Selections come from the placement of the slot layout only; they change the model and never
/// call out. Offers are published from the scheduled flush, and only when the published inputs
/// changed after quantization: the first one on a turn, later ones at most once per frame.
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

    /// What an offer was made of; names the offer a sample was rendered with.
    enum OfferKind {
        case bootstrap, bounded, unbounded
    }

    /// One published offer, kept in the window.
    struct OfferRecord: Equatable {
        let token: Int64
        let kind: OfferKind
        let maxWidthPixels: CGFloat?
    }

    /// Published offers kept to name the offer a sample was rendered with (Rev 11 §5.3).
    static let windowLimit = 16

    private struct Selection {
        let width: CGFloat?
    }

    /// What a publication compares.
    private struct PublishedInputs: Equatable {
        let kind: OfferKind
        let maxWidthPixels: CGFloat?
        let scale: CGFloat
        let direction: LayoutDirection
    }

    private let schedule: @MainActor (@escaping @MainActor () -> Void) -> Void
    private let postTurn: @MainActor (@escaping @MainActor () -> Void) -> Void
    private let publish: @MainActor (AdaptySlotOffer) -> Void
    private let invalidate: @MainActor () -> Void

    private(set) var state = OfferState.unknown
    /// Latest raw offer in points; `nil` = unbounded or none.
    private var rawOffer: CGFloat?
    /// Latest selection of an attach still unknown while the host width is unknown or zero.
    private var pendingSelection: Selection?

    /// Flow view width in points, `nil` when unknown.
    private(set) var hostWidth: CGFloat?
    private var direction = LayoutDirection.leftToRight
    private var scale: CGFloat = 1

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
    private(set) var appliedToken: Int64?
    /// Offer named by the token of the last applied sample; `nil` outside the window.
    private(set) var lastSampleOffer: OfferRecord?

    init(
        schedule: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void,
        postTurn: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void,
        publish: @escaping @MainActor (AdaptySlotOffer) -> Void,
        invalidate: @escaping @MainActor () -> Void
    ) {
        self.schedule = schedule
        self.postTurn = postTurn
        self.publish = publish
        self.invalidate = invalidate
    }

    // MARK: Offer

    /// From the placement of the slot layout: width in points, `nil` = unbounded.
    func select(width: CGFloat?) {
        guard !isEnded else { return }
        let selection = Selection(width: width)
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

    func setLayoutInputs(direction: LayoutDirection, scale: CGFloat) {
        guard !isEnded else { return }
        let scale = max(1, scale)
        guard direction != self.direction || scale != self.scale else { return }
        if scale != self.scale { invalidate() }
        self.direction = direction
        self.scale = scale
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
        let kind: OfferKind = switch state {
        case .bootstrap: .bootstrap
        default: rawOffer == nil ? .unbounded : .bounded
        }
        // Rule 1: min(raw offer, host width) in physical pixels; no numeric max otherwise.
        let limit = kind == .bounded ? rawOffer.map { min(pixels($0), hostPixels) } : nil
        let inputs = PublishedInputs(kind: kind, maxWidthPixels: limit, scale: scale, direction: direction)
        guard inputs != publishedInputs else { return }
        publishedInputs = inputs
        let offer = AdaptySlotOffer(token: nextToken, maxWidthPoints: limit.map { $0 / scale }, direction: direction)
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
        return previousState != state || previousRaw != rawOffer
    }

    private func markDirty() {
        isDirty = true
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard !isFlushScheduled, isReady, !isEnded else { return }
        isFlushScheduled = true
        let post = currentOffer == nil ? postTurn : schedule
        post { [weak self] in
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
    /// Names the slot view in `HostedSlotNodesKey`.
    let id = UUID()
    /// The slot view is in a removal transition: it is alive but no longer a part of the view tree.
    var isLeaving = false
    /// The attachment this slot view waits for.
    weak var awaited: HostedSlotAttachment?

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

    /// Takes no touch itself: an authored fallback drawn over it keeps its input.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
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

/// Renders a hosted custom element. The renderer is created on physical attach only.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
struct AdaptyUIHostedElementSlot: View {
    let registry: AdaptyUIHostedElementRegistry
    let occurrence: HostedElementOccurrence
    let factory: AdaptyHostedFactory
    let context: AdaptyUICustomElementContext
    let hostWidth: CGFloat?
    /// Authored fallback shown while there is no content; without one the slot is a reservation
    /// that draws and exposes nothing.
    var fallback: AnyView?

    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.displayScale) private var displayScale
    @StateObject private var sizing = AdaptyUIHostedSlotSizing()

    var body: some View {
        // Exactly one usable subtree: the fallback, or the content while ready. Both change in the
        // same update, so input and accessibility change hands at once.
        let contentShown = isContentShown
        let showsFallback = !contentShown && fallback != nil
        AdaptyUIHostedSlotLayout(sizing: sizing, generation: sizing.generation, showsFallback: showsFallback) {
            AdaptyUIHostedElementRepresentable(
                registry: registry,
                occurrence: occurrence,
                factory: factory,
                elementContext: context,
                hostWidth: hostWidth,
                layoutInputs: .init(direction: layoutDirection, scale: displayScale),
                contentShown: contentShown,
                sizing: sizing,
                generation: sizing.generation
            )
            if showsFallback, let fallback { fallback }
        }
        .preference(key: HostedSlotNodesKey.self, value: [HostedSlotNode(sizing)])
    }

    /// The attachment showed its first usable frame and has not ended. Before this view adopts it
    /// the registry is asked, so a ready attachment adopted again composes no fallback.
    private var isContentShown: Bool {
        if sizing.isContested { return false }
        guard let attachment = sizing.attachment ?? registry.peek(occurrence) else { return false }
        return attachment.isReady && !attachment.isEnded
    }
}

/// What a slot view gives the offer besides the width.
private struct AdaptyUIHostedLayoutInputs {
    let direction: LayoutDirection
    let scale: CGFloat
}

/// Answers sizing queries from the model (no side effects) and selects the offer in placement
/// only (Rev 11 rules 4–5, §4.3). SwiftUI runs layout on the main thread.
@available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
private struct AdaptyUIHostedSlotLayout: Layout {
    let sizing: AdaptyUIHostedSlotSizing
    /// Re-runs the layout when the sizing state changes.
    let generation: Int
    /// Without content (before the first usable frame and after the attach ended) the authored
    /// fallback (second subview) sizes the slot exactly as it would alone, so a surrender to it
    /// moves nothing.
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
    let registry: AdaptyUIHostedElementRegistry
    let occurrence: HostedElementOccurrence
    let factory: AdaptyHostedFactory
    let elementContext: AdaptyUICustomElementContext
    let hostWidth: CGFloat?
    let layoutInputs: AdaptyUIHostedLayoutInputs
    /// Opens the container's gate; changes in the same update as the fallback.
    let contentShown: Bool
    let sizing: AdaptyUIHostedSlotSizing
    /// Re-runs `updateUIView`: a promoted waiter delivers its context there, and no other field may differ.
    let generation: Int

    func makeUIView(context _: Context) -> AdaptyUIHostedElementFrameView {
        let frameView = AdaptyUIHostedElementFrameView()
        attach(into: frameView)
        return frameView
    }

    func updateUIView(_ frameView: AdaptyUIHostedElementFrameView, context _: Context) {
        // Another occurrence at this position (the slot is keyed by occurrence, so this is a
        // guard): the old one is let go and this one attaches; contexts never cross.
        // A waiting node stays unserved until the owner leaves; no re-attach on parent updates.
        if frameView.waitingOn?.occurrence == occurrence { return }
        if frameView.attachment?.occurrence != occurrence {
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
        attachment.setLayoutInputs(direction: inputs.direction, scale: inputs.scale)
    }

    private func attach(into frameView: AdaptyUIHostedElementFrameView) {
        let attachment = registry.attach(occurrence, factory: factory, context: elementContext, hostWidth: hostWidth)
        guard attachment.show(in: frameView, sizing: sizing) else { return }
        attachment.container.isContentShown = contentShown
        apply(layoutInputs, to: attachment)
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
