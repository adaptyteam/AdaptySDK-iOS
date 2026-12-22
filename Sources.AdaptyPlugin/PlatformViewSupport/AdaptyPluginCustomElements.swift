//
//  AdaptyPluginCustomElements.swift
//  AdaptyPlugin
//

#if canImport(UIKit)

import AdaptyUI
import Foundation

// Custom elements wire v1 of the plugin: the runtime's sessions façade, the request router and the
// change event.

// MARK: - Façade

@_spi(AdaptyCustomElementsHosting)
public extension AdaptyPlugin {
    /// Custom element sessions of this runtime; main thread only. A host opens its session through
    /// `open`; the wrapper calls `closeRuntime()` when its runtime ends (module invalidation).
    @MainActor
    static var customElementSessions: any PluginElementSessions {
        dispatchPrecondition(condition: .onQueue(.main))
        return CustomElementRouter.current.sessions
    }
}

// MARK: - Ordered entry

@_spi(AdaptyCustomElementsHosting)
public extension AdaptyPlugin {
    /// Runs one of the three custom element methods (list, send, surrender)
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
        case SlotWire.methodGet: decoded(SlotListRequestV1.self, router.currentSlots)
        case SlotWire.methodSend: decoded(SlotSendRequestV1.self, router.send)
        case SlotWire.methodSurrender: decoded(SlotSurrenderRequestV1.self, router.surrender)
        default: nil
        }
    }
}

// MARK: - Event

extension FlowViewEvent {
    /// `flow_view_custom_elements_changed`: the full list of one view.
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
        // Weak: the router owns the sessions.
        sessions.onChanged = { [weak self] in self?.emit($0) }
    }

    /// The reply is the list itself.
    func currentSlots(_ request: SlotListRequestV1) -> AdaptyJsonData {
        .success(sessions.currentSlots(viewId: request.viewId))
    }

    /// `false` for a stale handle or a refused message.
    func send(_ request: SlotSendRequestV1) -> AdaptyJsonData {
        .success(sessions.send(request.handle, payload: request.payload.mapValues(\.plainValue)))
    }

    /// Idempotent: a stale handle is also `true`.
    func surrender(_ request: SlotSurrenderRequestV1) -> AdaptyJsonData {
        sessions.surrender(request.handle)
        return .success()
    }

    /// Through the shared plugin handler, never a flow view's own handler: wrappers buffer the latter
    /// in a bounded pending queue that slot lists must not flood. A missed list comes back with the list request.
    private func emit(_ list: SlotSetV1) {
        guard let handler = eventHandler ?? AdaptyPlugin.sharedEventHandler else { return }
        handler.handle(event: FlowViewEvent.CustomElementsChanged(wire: SlotSetChangedEventV1(snapshot: list)))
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

#endif
