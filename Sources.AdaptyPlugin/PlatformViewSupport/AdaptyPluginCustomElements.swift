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
    /// `open` (or `AdaptyPluginFlowSetup`); the wrapper calls `closeRuntime()` when its runtime ends
    /// (module invalidation).
    @MainActor
    static var customElementSessions: any PluginElementSessions {
        dispatchPrecondition(condition: .onQueue(.main))
        return CustomElementRouter.current.sessions
    }
}

// MARK: - Ordered entry

@_spi(AdaptyCustomElementsHosting)
public extension AdaptyPlugin {
    /// Runs one of the four custom element methods (subscribe, unsubscribe, send, surrender)
    /// synchronously on the main actor, so calls made in order take effect in that order; `execute`
    /// does not know them. `nil` for any other method (nothing ran).
    @MainActor
    static func executeCustomElementRequest(method: String, withJson jsonData: AdaptyJsonData) -> AdaptyJsonData? {
        let router = CustomElementRouter.current
        func decoded<Request: Decodable>(_ type: Request.Type, _ route: (Request) -> AdaptyJsonData) -> AdaptyJsonData {
            do {
                return route(try jsonData.decode(type))
            } catch {
                let failure = AdaptyPluginError.decodingFailed(message: "Request params of method:\(method) is invalid", error)
                Log.plugin.error(failure.message)
                return .failure(failure)
            }
        }
        return switch method {
        case SlotWire.methodSubscribe: decoded(SlotSubscribeRequestV1.self, router.subscribe)
        case SlotWire.methodUnsubscribe: decoded(SlotUnsubscribeRequestV1.self, router.unsubscribe)
        case SlotWire.methodSend: decoded(SlotSendRequestV1.self, router.send)
        case SlotWire.methodSurrender: decoded(SlotSurrenderRequestV1.self, router.surrender)
        default: nil
        }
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

    /// `false` without a current session or for a stale key.
    func send(_ request: SlotSendRequestV1) -> AdaptyJsonData {
        let payload = request.payload.mapValues(\.plainValue)
        return .success(sessions.current(viewId: request.viewId)?.send(request.key, payload: payload) ?? false)
    }

    /// Idempotent: a stale key is also `true`.
    func surrender(_ request: SlotSurrenderRequestV1) -> AdaptyJsonData {
        sessions.current(viewId: request.viewId)?.surrender(request.key)
        return .success()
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
    /// `types`; otherwise the flow is ordinary and nothing opens.
    public func begin(viewId: String, types: Set<String>) -> Ticket {
        end()
        session = sessions.open(viewId: viewId, types: types)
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
        if isHosted { releaseConfiguration = { release(configuration) } }
        return configuration
    }
}

#endif
