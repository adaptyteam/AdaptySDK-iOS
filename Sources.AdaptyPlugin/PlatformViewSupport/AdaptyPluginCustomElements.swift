//
//  AdaptyPluginCustomElements.swift
//  AdaptyPlugin
//

#if canImport(UIKit)

import AdaptyUI
@_spi(AdaptyCustomElementsHosting) import AdaptyUIBuilder
import Foundation

// Custom elements wire v1 of the plugin: the runtime's sessions façade, the request router, the
// change event and the setup owner of an embedded flow host.

// MARK: - Façade

@_spi(AdaptyCustomElementsHosting)
public extension AdaptyPlugin {
    /// Custom element sessions of this runtime; main thread only. A host opens its session through
    /// `openForSetup` (or `AdaptyPluginFlowSetup`); the wrapper calls `closeRuntime()` when its
    /// runtime ends (module invalidation).
    @MainActor
    static var customElementSessions: any PluginElementSessions {
        dispatchPrecondition(condition: .onQueue(.main))
        return CustomElementRouter.current.sessions
    }
}

// MARK: - Ordered entry

@_spi(AdaptyCustomElementsHosting)
public extension AdaptyPlugin {
    /// The ordered entry of the four custom element methods (subscribe, unsubscribe, send, surrender).
    /// Decodes and routes synchronously on the main actor, so calls made in order reach the sessions
    /// (and a send the attachment's FIFO) in that order; unlike `execute`, nothing hops between the
    /// caller and the enqueue. `completion` runs exactly once: at once, or on a send's settlement.
    /// Returns `false` for any other method (nothing ran; use `execute`).
    @MainActor
    @discardableResult
    static func executeCustomElementRequest(
        method: String,
        withJson jsonData: AdaptyJsonData,
        completion: @escaping @MainActor (AdaptyJsonData) -> Void
    ) -> Bool {
        let router = CustomElementRouter.current
        func decoded<Request: AdaptyPluginRequest>(_ type: Request.Type, _ route: (Request) -> Void) {
            do {
                route(try jsonData.decode(type))
            } catch {
                let failure = AdaptyPluginError.decodingFailed(message: "Request params of method:\(Request.method) is invalid", error)
                Log.plugin.error(failure.message)
                completion(.failure(failure))
            }
        }
        switch method {
        case SlotWire.methodSubscribe:
            decoded(Request.AdaptyUISubscribeCustomElements.self) { completion(router.subscribe($0.wire)) }
        case SlotWire.methodUnsubscribe:
            decoded(Request.AdaptyUIUnsubscribeCustomElements.self) { completion(router.unsubscribe($0.wire)) }
        case SlotWire.methodSend:
            decoded(Request.AdaptyUISendCustomElementMessage.self) { router.send($0.wire, reply: completion) }
        case SlotWire.methodSurrender:
            decoded(Request.AdaptyUISurrenderCustomElement.self) { completion(router.surrender($0.wire)) }
        default:
            return false
        }
        return true
    }
}

// MARK: - Event

extension FlowViewEvent {
    /// `flow_view_custom_elements_changed`: the full set of one subscription.
    struct CustomElementsChanged: AdaptyPluginEvent {
        let id = SlotWire.eventChanged
        let wire: SlotSetChangedEventV1

        func encode(to encoder: any Encoder) throws {
            try wire.encode(to: encoder)
        }
    }
}

// MARK: - Router

/// Routes the custom element requests to the runtime's sessions. Replies and events encode through
/// the SlotWire DTOs, so required-nullable fields stay explicit nulls.
@MainActor
final class CustomElementRouter {
    /// The process runtime; tests swap it.
    static var current = CustomElementRouter()

    let sessions: HostedElementSessions
    /// `nil`: `AdaptyPlugin.sharedEventHandler`, read at emit time.
    private let eventHandler: (any EventHandler)?

    init(sessions: HostedElementSessions = HostedElementSessions(), eventHandler: (any EventHandler)? = nil) {
        self.sessions = sessions
        self.eventHandler = eventHandler
    }

    func subscribe(_ request: SlotSubscribeRequestV1) -> AdaptyJsonData {
        let subscriptionId = request.subscriptionId
        let snapshot = sessions.subscribe(viewId: request.viewId, subscriptionId: subscriptionId) { [weak self] set in
            self?.emit(SlotSetChangedEventV1(subscriptionId: subscriptionId, snapshot: set))
        }
        return .success(SlotSubscribeReplyV1(subscriptionId: subscriptionId, snapshot: snapshot))
    }

    func unsubscribe(_ request: SlotUnsubscribeRequestV1) -> AdaptyJsonData {
        sessions.unsubscribe(subscriptionId: request.subscriptionId)
        return .success()
    }

    /// Replies once the attachment settles the send; no current session or a stale key is `detached` at once.
    func send(_ request: SlotSendRequestV1) async -> AdaptyJsonData {
        await withCheckedContinuation { continuation in
            send(request) { continuation.resume(returning: $0) }
        }
    }

    /// Enqueues the send synchronously (the attachment's FIFO sees the caller's order); `reply` runs
    /// exactly once, on settlement.
    func send(_ request: SlotSendRequestV1, reply: @escaping @MainActor (AdaptyJsonData) -> Void) {
        guard let session = sessions.current(viewId: request.viewId) else {
            reply(.success(SlotSendReplyV1(status: .detached)))
            return
        }
        let payload = request.payload.mapValues(\.plainValue)
        session.send(request.key, payload: payload) { status in
            reply(.success(SlotSendReplyV1(status: status)))
        }
    }

    func surrender(_ request: SlotSurrenderRequestV1) -> AdaptyJsonData {
        let applied = sessions.current(viewId: request.viewId)?.surrender(request.key, reason: request.reason) ?? false
        return .success(SlotSurrenderReplyV1(applied: applied))
    }

    /// Through the shared plugin handler, never a flow view's own handler: wrappers buffer the latter
    /// in a bounded pending queue that slot sets must not flood. A dropped set is recovered by re-subscribe (D7).
    private func emit(_ wire: SlotSetChangedEventV1) {
        guard let handler = eventHandler ?? AdaptyPlugin.sharedEventHandler else { return }
        handler.handle(event: FlowViewEvent.CustomElementsChanged(wire: wire))
    }
}

extension SlotJSON {
    /// The plain JSON form UIBuilder hands to the flow script: null is `NSNull`, an integral
    /// number within ±(2^53−1) is an `Int`.
    var plainValue: any Sendable {
        switch self {
        case .null:
            return NSNull()
        case let .bool(value):
            return value
        case let .number(value):
            if value.rounded(.towardZero) == value, abs(value) <= Double(SlotWire.maxCounter) { return Int(value) }
            return value
        case let .string(value):
            return value
        case let .array(items):
            return items.map(\.plainValue)
        case let .object(fields):
            return fields.mapValues(\.plainValue)
        }
    }
}

// MARK: - Setup owner

/// Setup owner of one embedded flow host (a wrapper's native view). It opens the host's session
/// synchronously on main and hands its resolver to the flow configuration. A loaded configuration
/// is registered only for the current setup, and its hosted elements are released when the setup ends.
///
/// Host flow: `begin` on main at setup → `loadConfiguration(withJson:for:isHostCurrent:)` → build
/// the platform view only for a non-nil result → `end()` on re-setup and on host drop.
@_spi(AdaptyCustomElementsHosting)
@MainActor
public final class AdaptyPluginFlowSetup {
    /// One setup generation of the host.
    public struct Ticket: Equatable, Sendable {
        fileprivate let generation: UInt64
    }

    private let sessions: any PluginElementSessions
    private var generation: UInt64 = 0
    /// Releases the hosted elements of the registered configuration.
    private var releaseConfiguration: (@MainActor () -> Void)?

    /// The session of the current setup; `nil` for an ordinary flow.
    public private(set) var session: (any PluginElementSession)?

    public convenience init() {
        self.init(sessions: AdaptyPlugin.customElementSessions)
    }

    init(sessions: any PluginElementSessions) {
        self.sessions = sessions
    }

    /// The resolver of the current setup's configuration; `nil` keeps the app's resolver.
    public var customElementsResolver: (any AdaptyUICustomElementsResolver)? {
        session?.resolver
    }

    /// Ends the previous setup and starts a new one. A session opens only for a host declaring
    /// `types` with a supported `protocol`; otherwise the flow is ordinary and nothing opens.
    public func begin(viewId: String, types: Set<String>, protocol version: Int?) -> Ticket {
        end()
        session = sessions.openForSetup(viewId: viewId, types: types, protocol: version)
        return Ticket(generation: generation)
    }

    /// `ticket` is the host's current setup and its session, if any, is neither fenced nor closed.
    public func isCurrent(_ ticket: Ticket) -> Bool {
        ticket.generation == generation && session?.isOpen != false
    }

    /// Closes the current session, then releases the hosted elements of its configuration. Idempotent.
    public func end() {
        generation += 1
        let session = session
        let release = releaseConfiguration
        self.session = nil
        releaseConfiguration = nil
        session?.close()
        release?()
    }

    /// Loads the flow configuration of `ticket`'s setup with its resolver. `nil` when the setup or
    /// the host (`isHostCurrent`) is no longer current at completion: register nothing. Report a
    /// thrown error only while `isCurrent(ticket)` holds.
    @available(iOS 16.0, macOS 13.0, visionOS 1.0, *)
    public func loadConfiguration(
        withJson json: AdaptyJsonString,
        for ticket: Ticket,
        isHostCurrent: @MainActor () -> Bool = { true }
    ) async throws -> AdaptyUI.FlowConfiguration? {
        try await load(
            ticket: ticket,
            isHostCurrent: isHostCurrent,
            load: { try await AdaptyPlugin.getFlowViewConfiguration(withJson: json, customElementsResolver: $0) },
            release: { $0.customElementsViewModel.releaseHostedElements() }
        )
    }

    func load<Configuration>(
        ticket: Ticket,
        isHostCurrent: @MainActor () -> Bool,
        load: @MainActor (_ resolver: (any AdaptyUICustomElementsResolver)?) async throws -> Configuration,
        release: @escaping @MainActor (Configuration) -> Void
    ) async throws -> Configuration? {
        guard isCurrent(ticket) else { return nil }
        let isHosted = session != nil
        let configuration = try await load(session?.resolver)
        guard isHostCurrent(), isCurrent(ticket) else { return nil }
        // Each setup gets its own configuration, hence its own UIBuilder registry, which keeps the
        // session's composite alive: a latch keyed by the composite's identity cannot be reused.
        if isHosted { releaseConfiguration = { release(configuration) } }
        return configuration
    }
}

#endif
