//
//  AdaptyPluginElementSession.swift
//  AdaptyPlugin
//

#if canImport(UIKit)

import AdaptyUIBuilder
import AdaptyLogger
import QuartzCore
import UIKit

// Custom element sessions: one per host incarnation. Every slot attach gets a process-unique handle;
// the full list of a view's live slots is sent after a change, ordered by one process-wide version.

private let log = Log.plugin

// MARK: - Public surface

/// One host incarnation of an embedded flow view.
@_spi(AdaptyCustomElementsHosting)
@MainActor
public protocol PluginElementSession: AnyObject {
    /// `false` once closed, fenced by a newer session of its view or ended with its runtime.
    var isOpen: Bool { get }

    /// The flow view's resolver: one stable instance, hosted for the declared types.
    var resolver: any AdaptyUICustomElementsResolver { get }

    /// Inserts `child` into the slot; `nil` for a stale handle (of another session, unknown,
    /// surrendered or ended) or a failed insertion.
    func bind(_ handle: String, child: UIView) -> (any PluginElementBinding)?

    /// Retires every attachment; an empty list follows unless the session was replaced. Idempotent.
    func close()
}

/// One child bound to a slot. Stale calls are harmless no-ops.
@_spi(AdaptyCustomElementsHosting)
@MainActor
public protocol PluginElementBinding: AnyObject {
    /// The binding is current and the child is still in its slot.
    var isBound: Bool { get }

    func submitMeasuredSize(_ points: CGSize, forOffer token: Int64)

    /// Removes the child from the slot if it is still there.
    func unbind()
}

/// Sessions of one wrapper runtime.
@_spi(AdaptyCustomElementsHosting)
@MainActor
public protocol PluginElementSessions: AnyObject {
    /// Ends the current session of `viewId` and starts a new one. Empty `types`: `nil`, nothing changes.
    func open(viewId: String, types: Set<String>) -> (any PluginElementSession)?

    /// The JS runtime is gone: drops every session and unsent list; live slots show their fallback.
    func closeRuntime()
}

// MARK: - Scheduling

@MainActor
protocol PluginFrameScheduler {
    /// Runs a block on a later display frame; the returned closure cancels it.
    func postFrame(_ block: @escaping @MainActor () -> Void) -> @MainActor () -> Void

    /// Runs a block on a later main-queue turn, in the order of the posts.
    func postTurn(_ block: @escaping @MainActor () -> Void)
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

    func postTurn(_ block: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { block() }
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

// MARK: - Counters

/// Process-wide numbers of slots and lists; never reset.
@MainActor
final class SlotCounters {
    static let process = SlotCounters()

    private var lastHandle: Int64
    private var lastVersion: Int64

    init(lastHandle: Int64 = 0, lastVersion: Int64 = 0) {
        self.lastHandle = lastHandle
        self.lastVersion = lastVersion
    }

    func nextHandle() -> String {
        precondition(lastHandle < .max, "custom element handles exhausted")
        lastHandle += 1
        return "h" + String(lastHandle, radix: 36)
    }

    func nextVersion() -> Int64 {
        precondition(lastVersion < SlotWire.maxCounter, "custom element list versions exhausted")
        lastVersion += 1
        return lastVersion
    }
}

// MARK: - Registry

@MainActor
final class HostedElementSessions: PluginElementSessions {
    private final class Route {
        let viewId: String
        var session: HostedElementSession?
        /// The last list written down, sent or not.
        var last: SlotSetV1
        /// The first empty list is never due.
        var sentVersion: Int64

        init(viewId: String, version: Int64) {
            self.viewId = viewId
            last = SlotSetV1(viewId: viewId, version: version, slots: [])
            sentVersion = version
        }
    }

    /// Receives every due list.
    var onChanged: (@MainActor (SlotSetV1) -> Void)?

    private let scheduler: any PluginFrameScheduler
    private let counters: SlotCounters
    private var routes: [String: Route] = [:]
    /// Lists of the running flush that are not handed out yet.
    private var outbox: [SlotSetV1] = []
    private var cancelFrame: (@MainActor () -> Void)?

    init(
        scheduler: any PluginFrameScheduler = DisplayLinkFrameScheduler(),
        counters: SlotCounters = .process
    ) {
        self.scheduler = scheduler
        self.counters = counters
    }

    var routeCount: Int { routes.count }
    var attachmentCount: Int { routes.values.reduce(0) { $0 + ($1.session?.attachmentCount ?? 0) } }

    /// The current session of `viewId`.
    func current(viewId: String) -> HostedElementSession? {
        routes[viewId]?.session
    }

    func open(viewId: String, types: Set<String>) -> (any PluginElementSession)? {
        guard !types.isEmpty else { return nil }
        let route = route(viewId)
        let session = HostedElementSession(owner: self, viewId: viewId, counters: counters, types: types)
        let predecessor = route.session
        // The route moves to the new session before the predecessor ends: its close changes no list.
        route.session = session
        scheduleFlush()
        predecessor?.end(.fenced)
        return session
    }

    /// The newest list, an unsent change included; never sends and does not count as sent.
    /// An unknown view gets an empty list with a new version, newer than anything the consumer kept.
    func currentSlots(viewId: String) -> SlotSetV1 {
        guard let route = routes[viewId] else {
            return SlotSetV1(viewId: viewId, version: counters.nextVersion(), slots: [])
        }
        write(route)
        return route.last
    }

    /// `false` for a stale handle or a refused message.
    func send(_ handle: String, payload: [String: any Sendable]) -> Bool {
        session(owning: handle)?.send(handle, payload: payload) ?? false
    }

    /// A stale handle is a no-op.
    func surrender(_ handle: String) {
        session(owning: handle)?.surrender(handle)
    }

    func closeRuntime() {
        let sessions = routes.values.compactMap(\.session)
        routes.removeAll()
        outbox.removeAll()
        cancelFrame?()
        cancelFrame = nil
        sessions.forEach { $0.end(.runtimeLost) }
    }

    // MARK: Session callbacks

    func sessionChanged(_ session: HostedElementSession) {
        guard let route = routes[session.viewId], route.session === session else { return }
        scheduleFlush()
    }

    /// Two turns later: the sizing turn of the same layout pass is posted after `attached` and
    /// runs in between, so the frame does not announce the slot just before its first offer.
    func sessionAttached(_ session: HostedElementSession) {
        scheduler.postTurn { [weak self, weak session] in
            self?.scheduler.postTurn { [weak self, weak session] in
                guard let self, let session else { return }
                sessionChanged(session)
            }
        }
    }

    /// A first offer does not wait for a frame. The turn has nothing to do once a flush took the
    /// offer or the slot or its session went away.
    func sessionGotFirstOffer(_ session: HostedElementSession, handle: String) {
        scheduler.postTurn { [weak self, weak session] in
            guard let self, let session, session.unsentFirstOffers.contains(handle) else { return }
            flush(only: session.viewId)
        }
    }

    func sessionClosed(_ session: HostedElementSession) {
        guard let route = routes[session.viewId], route.session === session else { return }
        route.session = nil
        scheduleFlush()
    }

    // MARK: Lists

    private func route(_ viewId: String) -> Route {
        if let route = routes[viewId] { return route }
        let route = Route(viewId: viewId, version: counters.nextVersion())
        routes[viewId] = route
        return route
    }

    private func session(owning handle: String) -> HostedElementSession? {
        routes.values.first { $0.session?.owns(handle) == true }?.session
    }

    private func scheduleFlush() {
        guard cancelFrame == nil else { return }
        cancelFrame = scheduler.postFrame { [weak self] in
            self?.cancelFrame = nil
            self?.flush()
        }
    }

    /// Writes the current slots down as a new list if they differ from the last one.
    private func write(_ route: Route) {
        let slots = route.session?.records() ?? []
        guard slots != route.last.slots else { return }
        route.last = SlotSetV1(viewId: route.viewId, version: counters.nextVersion(), slots: slots)
    }

    /// Sends the newest list of every view that has a due one and forgets the closed views; with
    /// `viewId` only of that view, and a pending frame stays.
    private func flush(only viewId: String? = nil) {
        for route in routes.values where viewId == nil || route.viewId == viewId {
            route.session?.clearUnsentFirstOffers()
            write(route)
            if route.last.version > route.sentVersion {
                route.sentVersion = route.last.version
                outbox.append(route.last)
            }
            if route.session == nil { routes[route.viewId] = nil }
        }
        // The state is complete: a listener's change waits for the next flush, its `closeRuntime()`
        // empties the outbox.
        while !outbox.isEmpty {
            let list = outbox.removeFirst()
            onChanged?(list)
        }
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
    private let counters: SlotCounters
    private let types: Set<String>

    // Attach order is the order of the listed slots.
    private var handles: [String] = []
    private var entries: [String: Entry] = [:]
    /// Live slots whose first offer no flush has taken yet.
    private(set) var unsentFirstOffers: Set<String> = []
    private(set) var ending: Ending?

    var isOpen: Bool { ending == nil }
    var attachmentCount: Int { entries.count }

    /// Claims the declared types for good, also once the session has ended or is gone: they never
    /// reach the global resolver. One renderer per physical attach.
    private(set) lazy var lookup: AdaptyHostedLookup = { [types, weak self] type, id in
        guard types.contains(type) else { return nil }
        return { [weak self] in PluginSlotRenderer(session: self, customType: type, customId: id) }
    }

    private(set) lazy var resolver: any AdaptyUICustomElementsResolver = AdaptyUIHostedElements(lookup: lookup)

    init(owner: HostedElementSessions, viewId: String, counters: SlotCounters, types: Set<String>) {
        self.owner = owner
        self.viewId = viewId
        self.counters = counters
        self.types = types
    }

    func owns(_ handle: String) -> Bool {
        entries[handle] != nil
    }

    func bind(_ handle: String, child: UIView) -> (any PluginElementBinding)? {
        guard let binding = entries[handle]?.attachment.bind(child: child) else { return nil }
        return SlotBindingAdapter(binding)
    }

    func send(_ handle: String, payload: [String: any Sendable]) -> Bool {
        entries[handle]?.attachment.send(payload) ?? false
    }

    /// A stale handle is a no-op.
    func surrender(_ handle: String) {
        guard let entry = entries[handle] else { return }
        remove(handle)
        owner?.sessionChanged(self)
        entry.attachment.surrender()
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
        unsentFirstOffers.removeAll()
        if reason == .closed { owner?.sessionClosed(self) }
        attachments.forEach { Self.end($0, for: reason) }
    }

    func records() -> [SlotRecordV1] {
        handles.compactMap { entries[$0]?.occurrence.record }
    }

    func clearUnsentFirstOffers() {
        unsentFirstOffers.removeAll()
    }

    // MARK: Renderer callbacks

    /// The new handle, or `nil` when the session has ended (the attachment is ended at once).
    func attach(
        _ attachment: any AdaptySlotAttachment,
        customType: String,
        customId: String,
        context: AdaptyUICustomElementContext
    ) -> String? {
        if let ending {
            Self.end(attachment, for: ending)
            return nil
        }
        let handle = counters.nextHandle()
        let occurrence = SlotOccurrence(
            handle: handle,
            customType: customType,
            customId: customId,
            context: SlotProjection.context(context)
        )
        handles.append(handle)
        entries[handle] = Entry(attachment: attachment, occurrence: occurrence)
        owner?.sessionAttached(self)
        return handle
    }

    func updateContext(_ handle: String, _ context: AdaptyUICustomElementContext) {
        guard let occurrence = entries[handle]?.occurrence else { return }
        if occurrence.updateContext(SlotProjection.context(context)) { owner?.sessionChanged(self) }
    }

    func updateOffer(_ handle: String, _ offer: AdaptySlotOffer) {
        guard let occurrence = entries[handle]?.occurrence else { return }
        let isFirst = occurrence.offer == nil
        guard occurrence.updateOffer(SlotProjection.offer(offer)) else { return }
        if isFirst {
            unsentFirstOffers.insert(handle)
            owner?.sessionGotFirstOffer(self, handle: handle)
        } else {
            owner?.sessionChanged(self)
        }
    }

    func dispose(_ handle: String) {
        guard remove(handle) else { return }
        owner?.sessionChanged(self)
    }

    // MARK: Private

    @discardableResult
    private func remove(_ handle: String) -> Bool {
        guard entries.removeValue(forKey: handle) != nil else { return false }
        handles.removeAll { $0 == handle }
        unsentFirstOffers.remove(handle)
        return true
    }

    // A lost runtime will never render: fall back. A closed or replaced host just ends.
    private static func end(_ attachment: any AdaptySlotAttachment, for reason: Ending) {
        if reason == .runtimeLost {
            attachment.surrender()
        } else {
            attachment.retire()
        }
    }
}

// MARK: - Binding

/// The SPI face of UIBuilder's `package` binding.
@MainActor
final class SlotBindingAdapter: PluginElementBinding {
    private let binding: any AdaptySlotBinding

    init(_ binding: any AdaptySlotBinding) {
        self.binding = binding
    }

    var isBound: Bool { binding.isBound }

    func submitMeasuredSize(_ points: CGSize, forOffer token: Int64) {
        binding.submitMeasuredSize(points, forOffer: token)
    }

    func unbind() {
        binding.unbind()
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

    func attached(_ slot: any AdaptySlotAttachment, context: AdaptyUICustomElementContext) {
        guard !attachedOnce else { return }
        attachedOnce = true
        guard let session else {
            slot.retire()
            return
        }
        handle = session.attach(slot, customType: customType, customId: customId, context: context)
    }

    func update(context: AdaptyUICustomElementContext) {
        guard let handle else { return }
        session?.updateContext(handle, context)
    }

    func offer(_ offer: AdaptySlotOffer) {
        guard let handle else { return }
        session?.updateOffer(handle, offer)
    }

    func disposed() {
        guard let handle else { return }
        session?.dispose(handle)
    }
}

#endif
