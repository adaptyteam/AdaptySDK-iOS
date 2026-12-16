//
//  AdaptyPluginElementSession.swift
//  AdaptyPlugin
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) import AdaptyUIBuilder
import AdaptyLogger
import QuartzCore
import UIKit

// Custom element sessions (D7): one session per host incarnation (epoch), opaque handles per epoch,
// full active-slot snapshots per subscription ordered by (epoch, version). No ACK, no redelivery.

private let log = Log.plugin

// MARK: - Public surface

@_spi(AdaptyCustomElementsHosting)
public enum PluginElementSessionError: Error, Equatable {
    case unsupportedProtocol(Int)
}

/// One host incarnation of an embedded flow view.
@_spi(AdaptyCustomElementsHosting)
@MainActor
public protocol PluginElementSession: AnyObject {
    var viewId: String { get }

    /// Process-monotonic, unique per host incarnation.
    var epoch: Int64 { get }

    /// `false` once closed, fenced by a newer session of its view or ended with its runtime.
    var isOpen: Bool { get }

    /// The flow view's resolver: one stable composite, hosted for the declared types.
    var resolver: any AdaptyUICustomElementsResolver { get }

    /// `nil` for a stale key (other epoch, unknown, surrendered or ended handle).
    func beginBinding(_ key: SlotKey, child: UIView) -> (any AdaptySlotBinding)?

    /// `completion` runs exactly once; a stale key settles `detached` before this returns.
    func send(
        _ key: SlotKey,
        payload: [String: any Sendable],
        completion: @escaping @MainActor (AdaptySlotSendResult) -> Void
    )

    /// `false` when the key is stale or the handle already surrendered.
    func surrender(_ key: SlotKey, reason: AdaptySlotFailure) -> Bool

    /// Retires every attachment; publishes `slots: []` under this epoch unless replaced. Idempotent.
    func close()
}

/// Sessions and subscriptions of one wrapper runtime.
@_spi(AdaptyCustomElementsHosting)
@MainActor
public protocol PluginElementSessions: AnyObject {
    /// Opens a fresh epoch for `viewId`, fencing the current session of that view.
    func open(
        viewId: String,
        types: Set<String>,
        protocol version: Int
    ) throws(PluginElementSessionError) -> any PluginElementSession

    /// The setup path: `open` for a host declaring `types` with a supported protocol; otherwise
    /// `nil` (no session, the ordinary flow with the app's resolver). Never throws.
    func openForSetup(viewId: String, types: Set<String>, protocol version: Int?) -> (any PluginElementSession)?

    /// Idempotent per `subscriptionId`; returns the newest set, later sets go to `emit`.
    func subscribe(
        viewId: String,
        subscriptionId: String,
        emit: @escaping @MainActor (SlotSetV1) -> Void
    ) -> SlotSetV1

    /// Idempotent.
    func unsubscribe(subscriptionId: String)

    /// Drops every subscription and session; live occurrences surrender to their fallback.
    func closeRuntime()
}

// MARK: - Scheduling

/// Runs a block on a later display frame; the returned closure cancels it.
@MainActor
protocol PluginFrameScheduler {
    func postFrame(_ block: @escaping @MainActor () -> Void) -> @MainActor () -> Void
}

@MainActor
final class DisplayLinkFrameScheduler: PluginFrameScheduler {
    func postFrame(_ block: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        let target = FrameTarget(block)
        let link = CADisplayLink(target: target, selector: #selector(FrameTarget.tick(_:)))
        link.add(to: .main, forMode: .common)
        return {
            target.cancel()
            link.invalidate()
        }
    }

    @MainActor
    private final class FrameTarget: NSObject {
        private var block: (@MainActor () -> Void)?

        init(_ block: @escaping @MainActor () -> Void) {
            self.block = block
        }

        func cancel() {
            block = nil
        }

        @objc func tick(_ link: CADisplayLink) {
            link.invalidate()
            let block = block
            self.block = nil
            block?()
        }
    }
}

@MainActor
enum PluginElementEpochs {
    private static var last: Int64 = 0

    static func next() -> Int64 {
        last += 1
        precondition(last <= SlotWire.maxCounter, "custom elements epoch space exhausted")
        return last
    }
}

// MARK: - Registry

@MainActor
final class HostedElementSessions: PluginElementSessions {
    private final class Route {
        let viewId: String
        var session: HostedElementSession?
        /// Epoch of the newest session opened on this route: a close publishes under it.
        var lastOpenedEpoch: Int64?
        var published: SlotSetV1
        var dirty = false

        init(viewId: String) {
            self.viewId = viewId
            published = SlotSetV1(viewId: viewId, epoch: nil, version: 0, slots: [])
        }
    }

    private final class Subscription {
        let id: String
        let viewId: String
        let emit: @MainActor (SlotSetV1) -> Void
        var lastSent: SlotSetV1

        init(id: String, viewId: String, emit: @escaping @MainActor (SlotSetV1) -> Void, lastSent: SlotSetV1) {
            self.id = id
            self.viewId = viewId
            self.emit = emit
            self.lastSent = lastSent
        }
    }

    private let scheduler: any PluginFrameScheduler
    private let nextEpoch: @MainActor () -> Int64
    private var routes: [String: Route] = [:]
    // Insertion order: emits run in subscription order.
    private var subscriptions: [Subscription] = []
    private var cancelFrame: (@MainActor () -> Void)?

    init(
        scheduler: any PluginFrameScheduler = DisplayLinkFrameScheduler(),
        nextEpoch: @escaping @MainActor () -> Int64 = { PluginElementEpochs.next() }
    ) {
        self.scheduler = scheduler
        self.nextEpoch = nextEpoch
    }

    var subscriptionCount: Int { subscriptions.count }
    var routeCount: Int { routes.count }
    var attachmentCount: Int { routes.values.reduce(0) { $0 + ($1.session?.attachmentCount ?? 0) } }

    /// Seam for the routers: the current session of `viewId`.
    func current(viewId: String) -> HostedElementSession? {
        routes[viewId]?.session
    }

    func open(
        viewId: String,
        types: Set<String>,
        protocol version: Int
    ) throws(PluginElementSessionError) -> any PluginElementSession {
        guard version == SlotWire.protocolVersion else { throw .unsupportedProtocol(version) }
        let route = route(viewId)
        let session = HostedElementSession(owner: self, viewId: viewId, epoch: nextEpoch(), types: types)
        let predecessor = route.session
        // The route moves to the new session before the predecessor ends: its close publishes nothing.
        route.session = session
        route.lastOpenedEpoch = session.epoch
        markDirty(route)
        predecessor?.end(.fenced)
        return session
    }

    func openForSetup(viewId: String, types: Set<String>, protocol version: Int?) -> (any PluginElementSession)? {
        guard !types.isEmpty else { return nil }
        guard let version, version == SlotWire.protocolVersion else {
            log.warn("custom elements protocol \(version.map(String.init) ?? "nil") is not supported, view \(viewId) shows the ordinary flow")
            return nil
        }
        do {
            return try open(viewId: viewId, types: types, protocol: version)
        } catch {
            log.error("custom elements session for view \(viewId) failed to open: \(error)")
            return nil
        }
    }

    func subscribe(
        viewId: String,
        subscriptionId: String,
        emit: @escaping @MainActor (SlotSetV1) -> Void
    ) -> SlotSetV1 {
        let route = route(viewId)
        // The reply is never stale; the pending frame still emits this publication to the others.
        if route.dirty { publish(route) }
        let subscription = Subscription(id: subscriptionId, viewId: viewId, emit: emit, lastSent: route.published)
        var previousViewId: String?
        if let index = subscriptions.firstIndex(where: { $0.id == subscriptionId }) {
            previousViewId = subscriptions[index].viewId
            subscriptions[index] = subscription
        } else {
            subscriptions.append(subscription)
        }
        if let previousViewId, previousViewId != viewId { prune(previousViewId) }
        return route.published
    }

    func unsubscribe(subscriptionId: String) {
        guard let index = subscriptions.firstIndex(where: { $0.id == subscriptionId }) else { return }
        let removed = subscriptions.remove(at: index)
        prune(removed.viewId)
    }

    func closeRuntime() {
        let sessions = routes.values.compactMap(\.session)
        routes.removeAll()
        subscriptions.removeAll()
        cancelFrame?()
        cancelFrame = nil
        sessions.forEach { $0.end(.runtimeLost) }
    }

    // MARK: Session callbacks

    func sessionChanged(_ session: HostedElementSession) {
        guard let route = routes[session.viewId], route.session === session else { return }
        markDirty(route)
    }

    func sessionClosed(_ session: HostedElementSession) {
        guard let route = routes[session.viewId], route.session === session else { return }
        route.session = nil
        markDirty(route)
    }

    // MARK: Publication

    private func route(_ viewId: String) -> Route {
        if let route = routes[viewId] { return route }
        let route = Route(viewId: viewId)
        routes[viewId] = route
        return route
    }

    private func markDirty(_ route: Route) {
        route.dirty = true
        guard cancelFrame == nil else { return }
        cancelFrame = scheduler.postFrame { [weak self] in self?.onFrame() }
    }

    private func onFrame() {
        cancelFrame = nil
        for route in routes.values where route.dirty {
            publish(route)
        }
        for viewId in Array(routes.keys) {
            prune(viewId)
        }
        let due: [(Subscription, SlotSetV1)] = subscriptions.compactMap { subscription in
            guard let set = routes[subscription.viewId]?.published, set.supersedes(subscription.lastSent) else { return nil }
            return (subscription, set)
        }
        for (subscription, set) in due {
            subscription.lastSent = set
        }
        // Emits run after every mutation; a listener may change state, which goes to the next frame.
        for (subscription, set) in due where subscriptions.contains(where: { $0 === subscription }) {
            subscription.emit(set)
        }
    }

    private func publish(_ route: Route) {
        route.dirty = false
        let last = route.published
        guard let epoch = route.session?.epoch ?? route.lastOpenedEpoch else { return }
        let slots = route.session?.records() ?? []
        if last.epoch == epoch, last.slots == slots { return }
        let version = last.epoch == epoch ? last.version + 1 : 1
        route.published = SlotSetV1(viewId: route.viewId, epoch: epoch, version: version, slots: slots)
    }

    // A route without a host or a subscriber is dropped; a later subscribe starts from the no-host set.
    private func prune(_ viewId: String) {
        guard let route = routes[viewId], route.session == nil,
              !subscriptions.contains(where: { $0.viewId == viewId })
        else { return }
        routes[viewId] = nil
    }
}

// MARK: - Session

@MainActor
final class HostedElementSession: PluginElementSession {
    enum Ending {
        case closed, fenced, runtimeLost
    }

    private struct Entry {
        let attachment: any AdaptySlotAttachment
        let occurrence: SlotOccurrence
    }

    private weak var owner: HostedElementSessions?
    let viewId: String
    let epoch: Int64
    private let types: Set<String>

    // Attach order is the order of the published slots.
    private var handles: [String] = []
    private var entries: [String: Entry] = [:]
    private var handleCounter: Int64 = 0
    private(set) var ending: Ending?

    var isOpen: Bool { ending == nil }
    var attachmentCount: Int { entries.count }

    /// Claims the declared types while the session is open; one renderer per physical attach.
    private(set) lazy var lookup: AdaptyHostedLookup = { [weak self] type, id in
        guard let self, isOpen, types.contains(type) else { return nil }
        return { [weak self] in PluginSlotRenderer(session: self, customType: type, customId: id) }
    }

    // The surrender latch is keyed by the composite's identity: never recreate it.
    private(set) lazy var resolver: any AdaptyUICustomElementsResolver = AdaptyUIHostedElements(lookup: lookup)

    init(owner: HostedElementSessions, viewId: String, epoch: Int64, types: Set<String>) {
        self.owner = owner
        self.viewId = viewId
        self.epoch = epoch
        self.types = types
    }

    func beginBinding(_ key: SlotKey, child: UIView) -> (any AdaptySlotBinding)? {
        entry(key)?.attachment.beginBinding(child: child)
    }

    func send(
        _ key: SlotKey,
        payload: [String: any Sendable],
        completion: @escaping @MainActor (AdaptySlotSendResult) -> Void
    ) {
        guard let attachment = entry(key)?.attachment else {
            completion(.detached)
            return
        }
        // Enqueued synchronously: the attachment's FIFO sees the caller's order.
        attachment.send(payload, completion: completion)
    }

    func surrender(_ key: SlotKey, reason: AdaptySlotFailure) -> Bool {
        guard let entry = entry(key) else { return false }
        remove(key.handle)
        owner?.sessionChanged(self)
        entry.attachment.surrender(reason)
        return true
    }

    func close() {
        end(.closed)
    }

    /// State first, then the owner, then the attachments: callbacks see the ended session.
    func end(_ reason: Ending) {
        guard ending == nil else { return }
        ending = reason
        let attachments = handles.compactMap { entries[$0]?.attachment }
        handles.removeAll()
        entries.removeAll()
        if reason == .closed { owner?.sessionClosed(self) }
        attachments.forEach { Self.end($0, for: reason) }
    }

    func records() -> [SlotRecordV1] {
        handles.compactMap { entries[$0]?.occurrence.record }
    }

    // MARK: Renderer callbacks

    /// The new handle, or `nil` when the session has ended (the attachment is ended at once).
    func attach(
        _ attachment: any AdaptySlotAttachment,
        customType: String,
        customId: String,
        context: AdaptyUICustomElementContext,
        visibility: AdaptySlotVisibility
    ) -> String? {
        if let ending {
            Self.end(attachment, for: ending)
            return nil
        }
        handleCounter += 1
        let handle = "h" + String(handleCounter, radix: 36)
        let occurrence = SlotOccurrence(
            handle: handle,
            customType: customType,
            customId: customId,
            context: SlotProjection.context(context),
            visibility: visibility
        )
        handles.append(handle)
        entries[handle] = Entry(attachment: attachment, occurrence: occurrence)
        owner?.sessionChanged(self)
        return handle
    }

    func updateContext(_ handle: String, _ context: AdaptyUICustomElementContext) {
        guard let occurrence = entries[handle]?.occurrence else { return }
        if occurrence.updateContext(SlotProjection.context(context)) { owner?.sessionChanged(self) }
    }

    func updateOffer(_ handle: String, _ offer: AdaptySlotOffer) {
        guard let occurrence = entries[handle]?.occurrence else { return }
        if occurrence.updateOffer(SlotProjection.offer(offer)) { owner?.sessionChanged(self) }
    }

    func updateVisibility(_ handle: String, _ visibility: AdaptySlotVisibility) {
        guard let occurrence = entries[handle]?.occurrence else { return }
        if occurrence.updateVisibility(visibility) { owner?.sessionChanged(self) }
    }

    func dispose(_ handle: String) {
        guard remove(handle) else { return }
        owner?.sessionChanged(self)
    }

    // MARK: Private

    private func entry(_ key: SlotKey) -> Entry? {
        guard ending == nil, key.epoch == epoch else { return nil }
        return entries[key.handle]
    }

    @discardableResult
    private func remove(_ handle: String) -> Bool {
        guard entries.removeValue(forKey: handle) != nil else { return false }
        handles.removeAll { $0 == handle }
        return true
    }

    // A lost runtime will never render: fall back. A closed or replaced host just ends.
    private static func end(_ attachment: any AdaptySlotAttachment, for reason: Ending) {
        if reason == .runtimeLost {
            attachment.surrender(.rendererUnavailable)
        } else {
            attachment.retire()
        }
    }
}

// MARK: - Renderer

/// UIBuilder's renderer for one physical attach; feeds its session with projected state.
@MainActor
final class PluginSlotRenderer: AdaptyHostedElementRenderer {
    private(set) weak var session: HostedElementSession?
    private let customType: String
    private let customId: String
    private(set) var handle: String?
    private var attachedOnce = false

    init(session: HostedElementSession?, customType: String, customId: String) {
        self.session = session
        self.customType = customType
        self.customId = customId
    }

    func attached(_ slot: any AdaptySlotAttachment, context: AdaptyUICustomElementContext, visibility: AdaptySlotVisibility) {
        guard !attachedOnce else { return }
        attachedOnce = true
        guard let session else {
            slot.retire()
            return
        }
        handle = session.attach(slot, customType: customType, customId: customId, context: context, visibility: visibility)
    }

    func update(context: AdaptyUICustomElementContext) {
        guard let handle else { return }
        session?.updateContext(handle, context)
    }

    func offer(_ offer: AdaptySlotOffer) {
        guard let handle else { return }
        session?.updateOffer(handle, offer)
    }

    func visibilityChanged(_ visibility: AdaptySlotVisibility) {
        guard let handle else { return }
        session?.updateVisibility(handle, visibility)
    }

    func disposed() {
        guard let handle else { return }
        session?.dispose(handle)
    }
}

#endif
