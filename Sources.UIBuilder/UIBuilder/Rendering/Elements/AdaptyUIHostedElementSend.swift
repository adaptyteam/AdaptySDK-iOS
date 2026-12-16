//
//  AdaptyUIHostedElementSend.swift
//  AdaptyUIBuilder
//

#if canImport(UIKit)

import Foundation

// Sends of a hosted attachment (Rev 8 §7 with D3): one pre-bind FIFO per attachment, a 2 s
// monotonic deadline per entry checked right before dispatch, exactly-once settlement.

/// Time, timers and the script hand-off of hosted sends; injectable for tests.
@MainActor
struct HostedSendEnvironment {
    /// Monotonic milliseconds.
    var now: @MainActor () -> Int64
    /// Runs `block` on the main thread after `delayMillis`; the returned closure cancels it.
    var schedule: @MainActor (_ delayMillis: Int64, _ block: @escaping @MainActor () -> Void) -> @MainActor () -> Void
    /// Hands the payload to the flow script, attributed to the element of `context`.
    var dispatch: @MainActor (_ context: AdaptyUICustomElementContext, _ payload: [String: any Sendable]) -> AdaptySlotSendResult

    static let live = HostedSendEnvironment(
        now: { Int64(DispatchTime.now().uptimeNanoseconds / 1_000_000) },
        schedule: { delay, block in
            let item = DispatchWorkItem { MainActor.assumeIsolated { block() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(Int(delay)), execute: item)
            return { item.cancel() }
        },
        dispatch: { context, payload in context.dispatchMessage(payload) }
    )
}

/// What a send to a hosted attachment meets right now.
enum HostedSendGate {
    /// Retired or disposed.
    case ended
    /// No confirmed bind (`didMount` of the live lease): the send waits.
    case unbound
    /// The element's effective enabled state (ancestors included) is off.
    case disabled
    case ready
}

/// The one send queue of a hosted attachment. Every send settles exactly once; an expired entry is
/// never dispatched. Main thread only.
@MainActor
final class HostedSendQueue {
    static let limit = 16
    static let timeoutMillis: Int64 = 2_000

    private final class Entry {
        let payload: [String: any Sendable]
        let deadline: Int64
        var cancelTimer: (@MainActor () -> Void)?
        private var completion: (@MainActor (AdaptySlotSendResult) -> Void)?

        init(payload: [String: any Sendable], deadline: Int64, completion: @escaping @MainActor (AdaptySlotSendResult) -> Void) {
            self.payload = payload
            self.deadline = deadline
            self.completion = completion
        }

        /// Marks settled before calling out, so a re-entrant settle is a no-op.
        @MainActor
        func settle(_ result: AdaptySlotSendResult) {
            guard let completion else { return }
            self.completion = nil
            cancelTimer?()
            cancelTimer = nil
            completion(result)
        }
    }

    private let environment: HostedSendEnvironment
    private let gate: @MainActor () -> HostedSendGate
    private let dispatch: @MainActor ([String: any Sendable]) -> AdaptySlotSendResult

    private var entries: [Entry] = []
    private var isDraining = false

    var pendingCount: Int { entries.count }

    init(
        environment: HostedSendEnvironment,
        gate: @escaping @MainActor () -> HostedSendGate,
        dispatch: @escaping @MainActor ([String: any Sendable]) -> AdaptySlotSendResult
    ) {
        self.environment = environment
        self.gate = gate
        self.dispatch = dispatch
    }

    /// Ended → `detached`; not plain JSON → `invalid`; disabled → `disabled` (also before the
    /// bind); ready with nothing queued → dispatched now; 16 queued → `queueFull`; otherwise queued.
    func send(_ payload: [String: any Sendable], completion: @escaping @MainActor (AdaptySlotSendResult) -> Void) {
        let gate = gate()
        if gate == .ended { return completion(.detached) }
        guard HostedSendPayload.isSendable(payload) else { return completion(.invalid) }
        if gate == .disabled { return completion(.disabled) }
        if gate == .ready, entries.isEmpty, !isDraining { return completion(dispatch(payload)) }
        guard entries.count < Self.limit else { return completion(.queueFull) }

        // Behind the queued ones, also during a drain, so dispatch order is call order.
        let entry = Entry(payload: payload, deadline: environment.now() + Self.timeoutMillis, completion: completion)
        entries.append(entry)
        entry.cancelTimer = environment.schedule(Self.timeoutMillis) { [weak self, weak entry] in
            guard let self, let entry, let index = entries.firstIndex(where: { $0 === entry }) else { return }
            entries.remove(at: index)
            entry.settle(.timedOut)
        }
        if gate == .ready { drain() }
    }

    /// On a confirmed bind: FIFO, each entry rechecked right before dispatch; stops while unbound.
    func drain() {
        guard !isDraining else { return }
        isDraining = true
        defer { isDraining = false }
        while true {
            let gate = gate()
            guard gate != .unbound, !entries.isEmpty else { break }
            let entry = entries.removeFirst()
            let result: AdaptySlotSendResult =
                if gate == .ended { .detached }
                else if environment.now() >= entry.deadline { .timedOut }
                else if gate == .disabled { .disabled }
                else { dispatch(entry.payload) }
            entry.settle(result)
        }
    }

    /// Settles every pending entry; call after the lifecycle transition is complete. The queue is
    /// emptied first, so a completion that sends again meets the new state, not these entries.
    func failAll(_ result: AdaptySlotSendResult = .detached) {
        let pending = entries
        entries.removeAll()
        pending.forEach { $0.settle(result) }
    }
}

/// Plain JSON only: `nil`/`NSNull`, strings, booleans, finite numbers, arrays and dictionaries with
/// string keys, acyclic and at most `maxDepth` deep. Anything else is `invalid` rather than turned
/// into `null` on the way to the script, as the void `sendMessage` does.
enum HostedSendPayload {
    static let maxDepth = 128

    static func isSendable(_ payload: [String: any Sendable]) -> Bool {
        var ancestors = Set<ObjectIdentifier>()
        return isJSON(payload, depth: 0, ancestors: &ancestors)
    }

    private static func isJSON(_ value: Any, depth: Int, ancestors: inout Set<ObjectIdentifier>) -> Bool {
        let mirror = Mirror(reflecting: value)
        if mirror.displayStyle == .optional {
            guard let wrapped = mirror.children.first?.value else { return true }
            return isJSON(wrapped, depth: depth, ancestors: &ancestors)
        }
        switch value {
        case is NSNull, is String, is Bool:
            return true
        case let number as Double:
            return number.isFinite
        case let number as Float:
            return number.isFinite
        case let number as CGFloat:
            return number.isFinite
        case is any BinaryInteger:
            return true
        case let number as NSNumber:
            return number.doubleValue.isFinite
        default:
            break
        }

        let isArray = value is [Any]
        let isDictionary = !isArray && value is [AnyHashable: Any]
        guard isArray || isDictionary, depth < maxDepth else { return false }

        // Only Foundation collections are references that can form a cycle.
        var identity: ObjectIdentifier?
        if type(of: value) is AnyClass {
            let id = ObjectIdentifier(value as AnyObject)
            guard ancestors.insert(id).inserted else { return false }
            identity = id
        }
        defer { identity.map { _ = ancestors.remove($0) } }

        if let array = value as? [Any] {
            return array.allSatisfy { isJSON($0, depth: depth + 1, ancestors: &ancestors) }
        }
        guard let dictionary = value as? [AnyHashable: Any] else { return false }
        return dictionary.allSatisfy { key, item in
            key.base is String && isJSON(item, depth: depth + 1, ancestors: &ancestors)
        }
    }
}

#endif
