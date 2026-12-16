//
//  HostedElementSendTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) @testable import AdaptyUIBuilder
import SwiftUI
import Testing
import UIKit

/// Sends of a hosted attachment (Rev 8 §7 with D3): pre-bind FIFO of 16, a 2 s monotonic deadline
/// checked right before dispatch, exactly-once settlement, `detached` after the attachment ends.
@Suite("Hosted custom element send", .serialized)
@MainActor
struct HostedElementSendTests {
    // MARK: Rendered flow

    @Test("A bound, enabled element's send reaches the script and is accepted")
    func boundEnabledSendIsAccepted() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }
        _ = try flow.bindMounted()

        let result = await flow.attachment.send(["probe": "1"])
        #expect(result == .accepted)
        #expect(flow.receipts == ["hero:1"])
    }

    @Test("A disabled element's send is rejected at once, before and after the bind")
    func disabledSendIsRejected() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }
        try flow.setOwnEnabled(false)
        try await flow.waitUntil { flow.renderer.enabled.last == false }

        let results = Results()
        flow.attachment.send(["probe": "1"], completion: results.record)
        #expect(results.values == [.disabled])
        _ = try flow.bindMounted()
        flow.attachment.send(["probe": "2"], completion: results.record)
        #expect(results.values == [.disabled, .disabled])
        #expect(flow.receipts.isEmpty)

        try flow.setOwnEnabled(true)
        try await flow.waitUntil { flow.renderer.enabled.last == true }
        flow.attachment.send(["probe": "3"], completion: results.record)
        #expect(results.values == [.disabled, .disabled, .accepted])
        #expect(flow.receipts == ["hero:3"])
    }

    @Test("A disabled ancestor makes the context disabled and the send rejected")
    func disabledAncestorRejectsSend() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }
        _ = try flow.bindMounted()
        try flow.setStackEnabled(false)
        try await flow.waitUntil { flow.renderer.enabled.last == false }
        #expect(flow.renderer.lastContext?.isEnabled == false)

        #expect(await flow.attachment.send(["probe": "1"]) == .disabled)
        #expect(flow.receipts.isEmpty)

        try flow.setStackEnabled(true)
        try await flow.waitUntil { flow.renderer.enabled.last == true }
        #expect(await flow.attachment.send(["probe": "2"]) == .accepted)
        #expect(flow.receipts == ["hero:2"])
    }

    @Test("An enabled send before the bind waits for didMount, not for beginBinding")
    func enabledSendBeforeVisibilityQueues() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }

        let results = Results()
        flow.attachment.send(["probe": "1"], completion: results.record)
        #expect(results.values.isEmpty)

        let binding = try flow.bindHeld()
        #expect(results.values.isEmpty)
        // A send between beginBinding and didMount waits too.
        flow.attachment.send(["probe": "2"], completion: results.record)
        #expect(results.values.isEmpty)
        #expect(flow.receipts.isEmpty)

        binding.didMount()
        #expect(results.values == [.accepted, .accepted])
        #expect(flow.receipts == ["hero:1", "hero:2"])
    }

    @Test("didMount drains in FIFO order; a send made during the drain goes behind it")
    func drainOnDidMountIsFifo() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }
        let attachment = flow.attachment

        let settled = Recorder<String>()
        let record = { (probe: String) in { @MainActor (result: AdaptySlotSendResult) in settled.add("\(probe):\(result.rawValue)") } }
        attachment.send(["probe": "1"]) { result in
            record("1")(result)
            attachment.send(["probe": "4"], completion: record("4"))
        }
        attachment.send(["probe": "2"], completion: record("2"))
        attachment.send(["probe": "3"], completion: record("3"))
        #expect(settled.items.isEmpty)

        _ = try flow.bindMounted()
        #expect(settled.items == ["1:accepted", "2:accepted", "3:accepted", "4:accepted"])
        #expect(flow.receipts == ["hero:1", "hero:2", "hero:3", "hero:4"])

        // Drained: the next send is direct.
        attachment.send(["probe": "5"], completion: record("5"))
        #expect(settled.items.last == "5:accepted")
    }

    @Test("Only the 17th pending send is rejected with queueFull, at once")
    func seventeenthSendIsQueueFull() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }

        let settled = Recorder<String>()
        for index in 1 ... 17 {
            flow.attachment.send(["probe": "\(index)"]) { settled.add("\(index):\($0.rawValue)") }
        }
        #expect(settled.items == ["17:queue_full"])

        _ = try flow.bindMounted()
        #expect(settled.items == ["17:queue_full"] + (1 ... 16).map { "\($0):accepted" })
        #expect(flow.receipts == (1 ... 16).map { "hero:\($0)" })
    }

    @Test("An entry past its deadline at bind time is timedOut and never dispatched")
    func expiredEntryNeverDispatched() async throws {
        let time = FakeTime()
        let flow = try SendFlow(environment: time.environment())
        try await flow.waitUntil { flow.renderers.count == 1 }

        let results = Results()
        flow.attachment.send(["probe": "A"], completion: results.record)
        time.advance(to: 1_000)
        flow.attachment.send(["probe": "B"], completion: results.record)

        // Bound at 2.5 s while A's timer has not fired yet.
        time.advance(to: 2_500, fireTimers: false)
        _ = try flow.bindMounted()
        #expect(results.values == [.timedOut, .accepted])
        #expect(flow.receipts == ["hero:B"])
        #expect(time.liveTimers == 0)
    }

    @Test("A send whose slot never binds settles timedOut on its timer")
    func neverBoundSendTimesOutOnItsTimer() async throws {
        let time = FakeTime()
        let flow = try SendFlow(environment: time.environment())
        try await flow.waitUntil { flow.renderers.count == 1 }

        let results = Results()
        flow.attachment.send(["probe": "1"], completion: results.record)
        time.advance(to: 1_999)
        #expect(results.values.isEmpty)
        time.advance(to: 2_000)
        #expect(results.values == [.timedOut])

        _ = try flow.bindMounted()
        #expect(results.values == [.timedOut])
        #expect(flow.receipts.isEmpty)
    }

    @Test("With the production clock and timers, an unbound send settles timedOut after 2 s")
    func liveTimerSettlesUnboundSend() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }

        let results = Results()
        let start = ContinuousClock.now
        flow.attachment.send(["probe": "1"], completion: results.record)
        try await pollUntil(timeout: .seconds(4)) { !results.values.isEmpty }
        let elapsed = ContinuousClock.now - start
        #expect(results.values == [.timedOut])
        #expect(elapsed >= .milliseconds(1_900))
        #expect(flow.attachment.pendingSendCount == 0)
        #expect(flow.receipts.isEmpty)
    }

    @Test("Disposal settles pending sends detached after the transition is complete")
    func disposeSettlesPendingDetachedAfterTransition() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }
        let attachment = flow.attachment
        let renderer = flow.renderer

        let observed = Recorder<String>()
        for probe in ["1", "2"] {
            attachment.send(["probe": probe]) { result in
                observed.add(
                    "\(probe):\(result.rawValue):disposed=\(attachment.isDisposed)"
                        + ":events=\(renderer.events.joined(separator: ","))"
                        + ":bind=\(attachment.beginBinding(child: UIView()) == nil ? "nil" : "live")"
                )
            }
        }
        #expect(observed.items.isEmpty)

        flow.model.shown = false
        try await flow.waitUntil { attachment.isDisposed }
        #expect(observed.items == [
            "1:detached:disposed=true:events=attached,disposed:bind=nil",
            "2:detached:disposed=true:events=attached,disposed:bind=nil",
        ])
        #expect(await attachment.send(["probe": "3"]) == .detached)
        #expect(flow.receipts.isEmpty)
    }

    @Test("Host replaced while a send waits for bind: detached once, A's late bind dispatches nothing")
    func retireBlocksLateBindDispatch() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }
        let slotA = flow.attachment

        let resultsA = Results()
        let heldBindingA = try flow.bindHeld()
        slotA.send(["probe": "A"], completion: resultsA.record)
        #expect(resultsA.values.isEmpty)

        slotA.retire()
        #expect(resultsA.values == [.detached])
        #expect(slotA.beginBinding(child: UIView()) == nil)

        // Host B takes the occurrence.
        flow.model.shown = false
        try await flow.waitUntil { slotA.isDisposed }
        flow.model.shown = true
        try await flow.waitUntil { flow.renderers.count == 2 }
        #expect(flow.attachment !== slotA)
        #expect(flow.receipts.isEmpty)

        let resultsB = Results()
        _ = try flow.bindMounted()
        flow.attachment.send(["probe": "B"], completion: resultsB.record)
        #expect(resultsB.values == [.accepted])

        // A's held bind is released late: nothing reaches the script from A.
        heldBindingA.didMount()
        slotA.send(["probe": "A2"], completion: resultsA.record)
        #expect(resultsA.values == [.detached, .detached])
        #expect(flow.receipts == ["hero:B"])
    }

    @Test("A failed hand-off to the script is unavailable, queued or direct")
    func dispatchFailureIsUnavailable() async throws {
        let failing = Flag(true)
        var environment = HostedSendEnvironment.live
        environment.dispatch = { context, payload in
            failing.value
                ? context.dispatchMessage(payload, handOff: { _ in throw HandOffFailure() })
                : context.dispatchMessage(payload)
        }
        let flow = try SendFlow(environment: environment)
        try await flow.waitUntil { flow.renderers.count == 1 }

        let results = Results()
        flow.attachment.send(["probe": "1"], completion: results.record)
        _ = try flow.bindMounted()
        #expect(results.values == [.unavailable])
        flow.attachment.send(["probe": "2"], completion: results.record)
        #expect(results.values == [.unavailable, .unavailable])
        #expect(flow.receipts.isEmpty)

        failing.value = false
        flow.attachment.send(["probe": "3"], completion: results.record)
        #expect(results.values == [.unavailable, .unavailable, .accepted])
        #expect(flow.receipts == ["hero:3"])
    }

    @Test("The public void sendMessage still dispatches directly: no queue, no enabled gate")
    func voidSendMessageUnchanged() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }
        let context = try #require(flow.renderer.lastContext)

        // Unbound: no wait.
        context.sendMessage(["probe": "1"])
        #expect(flow.receipts == ["hero:1"])

        // Disabled: no gate.
        try flow.setOwnEnabled(false)
        try await flow.waitUntil { flow.renderer.enabled.last == false }
        let disabled = try #require(flow.renderer.lastContext)
        disabled.sendMessage(["probe": "2"])
        #expect(flow.receipts == ["hero:1", "hero:2"])

        // The result-returning form behind it.
        #expect(disabled.dispatchMessage(["probe": "3"]) == .accepted)
        #expect(flow.receipts == ["hero:1", "hero:2", "hero:3"])
        #expect(flow.attachment.pendingSendCount == 0)
    }

    // MARK: Queue

    @Test("Queue: an expired entry is never dispatched, even before its timer fires")
    func queueExpiredEntryNeverDispatched() {
        let time = FakeTime()
        let probe = QueueProbe(time: time)
        probe.gate = .unbound
        let results = Results()
        probe.queue.send(["n": 1], completion: results.record)
        time.advance(to: 1_000)
        probe.queue.send(["n": 2], completion: results.record)

        time.advance(to: 2_500, fireTimers: false)
        probe.gate = .ready
        probe.queue.drain()
        #expect(results.values == [.timedOut, .accepted])
        #expect(probe.dispatched == [2])
        #expect(time.liveTimers == 0)

        // A late timer changes nothing.
        time.fireAll()
        #expect(results.values == [.timedOut, .accepted])
    }

    @Test("Queue: a payload that is not plain JSON is invalid and never dispatched")
    func invalidPayloadIsRejectedBeforeDispatch() {
        let probe = QueueProbe(time: FakeTime())
        let results = Results()
        let invalid: [[String: any Sendable]] = [
            ["n": Double.nan],
            ["n": Double.infinity],
            ["n": Float.nan],
            ["list": [1.0, Double.infinity] as [Double]],
            ["map": [1: "a"] as [Int: String]],
            ["value": Opaque()],
            ["deep": nested(depth: HostedSendPayload.maxDepth + 1)],
        ]
        for payload in invalid {
            probe.queue.send(payload, completion: results.record)
        }
        #expect(results.values == Array(repeating: .invalid, count: invalid.count))
        #expect(probe.dispatched.isEmpty)

        let valid: [String: any Sendable] = [
            "n": 1, "x": 1.5, "s": "a", "b": true, "null": NSNull(), "none": String?.none,
            "list": [1, 2] as [Int], "map": ["k": ["v": [false]] as [String: [Bool]]] as [String: any Sendable],
            "number": NSNumber(value: 3), "deep": nested(depth: HostedSendPayload.maxDepth - 2),
        ]
        probe.queue.send(valid, completion: results.record)
        #expect(results.values.last == .accepted)
        #expect(probe.dispatched.count == 1)
    }

    @Test("Queue: failAll settles each entry once, cancels the timers, and a re-entrant send meets the new state")
    func failAllSettlesOnceAndCancelsTimers() {
        let time = FakeTime()
        let probe = QueueProbe(time: time)
        probe.gate = .unbound
        let settled = Recorder<String>()
        probe.queue.send(["n": 1]) { result in
            settled.add("1:\(result.rawValue)")
            // Re-entrant: ended now, so this one is detached at once and not queued.
            probe.queue.send(["n": 9]) { settled.add("9:\($0.rawValue)") }
            probe.queue.failAll()
        }
        probe.queue.send(["n": 2]) { settled.add("2:\($0.rawValue)") }
        #expect(time.liveTimers == 2)

        probe.gate = .ended
        probe.queue.failAll()
        #expect(settled.items == ["1:detached", "9:detached", "2:detached"])
        #expect(time.liveTimers == 0)
        #expect(probe.queue.pendingCount == 0)
        time.fireAll()
        #expect(settled.items.count == 3)
    }

    @Test("Queue: a send made by a completion during failAll is kept, not dropped")
    func failAllKeepsSendsMadeDuringIt() {
        let probe = QueueProbe(time: FakeTime())
        probe.gate = .unbound
        let settled = Recorder<String>()
        probe.queue.send(["n": 1]) { result in
            settled.add("1:\(result.rawValue)")
            probe.queue.send(["n": 9]) { settled.add("9:\($0.rawValue)") }
        }
        probe.queue.send(["n": 2]) { settled.add("2:\($0.rawValue)") }

        probe.queue.failAll(.unavailable)
        #expect(settled.items == ["1:unavailable", "2:unavailable"])
        #expect(probe.queue.pendingCount == 1)

        probe.gate = .ready
        probe.queue.drain()
        #expect(settled.items == ["1:unavailable", "2:unavailable", "9:accepted"])
        #expect(probe.dispatched == [9])
    }

    @Test("Queue: an attachment that ends inside a drain completion settles the rest detached, once")
    func endDuringDrainSettlesRestOnce() {
        let probe = QueueProbe(time: FakeTime())
        probe.gate = .unbound
        let settled = Recorder<String>()
        probe.queue.send(["n": 1]) { result in
            settled.add("1:\(result.rawValue)")
            probe.gate = .ended
            probe.queue.failAll()
        }
        probe.queue.send(["n": 2]) { settled.add("2:\($0.rawValue)") }
        probe.queue.send(["n": 3]) { settled.add("3:\($0.rawValue)") }

        probe.gate = .ready
        probe.queue.drain()
        #expect(settled.items == ["1:accepted", "2:detached", "3:detached"])
        #expect(probe.dispatched == [1])
    }

    @Test("Queue: the drain stops when the slot is unbound again; pre-bind entries settle disabled if the element is disabled at bind")
    func drainStopsWhenUnboundAgain() {
        let probe = QueueProbe(time: FakeTime())
        probe.gate = .unbound
        let results = Results()
        probe.queue.send(["n": 1]) { result in
            results.record(result)
            probe.gate = .unbound
        }
        probe.queue.send(["n": 2], completion: results.record)
        probe.queue.send(["n": 3], completion: results.record)

        probe.gate = .ready
        probe.queue.drain()
        #expect(results.values == [.accepted])
        #expect(probe.queue.pendingCount == 2)

        // Queued while enabled, disabled when the bind comes.
        probe.gate = .disabled
        probe.queue.drain()
        #expect(results.values == [.accepted, .disabled, .disabled])
        #expect(probe.dispatched == [1])
    }
}

// MARK: - Harness

@MainActor
private func pollUntil(
    timeout: Duration = .seconds(3),
    sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: () -> Bool
) async throws {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else {
            throw PollTimeout(timeout: timeout, sourceLocation: sourceLocation)
        }
        try await Task.sleep(for: .milliseconds(10))
    }
}

private struct PollTimeout: Error, CustomStringConvertible {
    let timeout: Duration
    let sourceLocation: SourceLocation
    var description: String { "condition not met within \(timeout) at \(sourceLocation)" }
}

private struct HandOffFailure: Error {}

private struct Opaque: Sendable {}

private func nested(depth: Int) -> [String: any Sendable] {
    var value: [String: any Sendable] = [:]
    for _ in 0 ..< depth { value = ["a": value] }
    return value
}

@MainActor
private final class Flag {
    var value: Bool
    init(_ value: Bool) { self.value = value }
}

@MainActor
private final class Recorder<Item> {
    private(set) var items: [Item] = []
    func add(_ item: Item) { items.append(item) }
}

@MainActor
private final class Results {
    private(set) var values: [AdaptySlotSendResult] = []

    var record: @MainActor (AdaptySlotSendResult) -> Void {
        { [self] in values.append($0) }
    }
}

/// Monotonic time and timers the test moves by hand.
@MainActor
private final class FakeTime {
    private struct Timer {
        let id: Int
        let fireAt: Int64
        let block: @MainActor () -> Void
    }

    private(set) var now: Int64 = 0
    private var timers: [Timer] = []
    private var nextId = 0

    var liveTimers: Int { timers.count }

    func environment(dispatch: @escaping @MainActor (AdaptyUICustomElementContext, [String: any Sendable]) -> AdaptySlotSendResult = HostedSendEnvironment.live.dispatch) -> HostedSendEnvironment {
        HostedSendEnvironment(
            // Strong: the environment keeps its time alive, also past the test.
            now: { self.now },
            schedule: { delay, block in self.schedule(delay, block) },
            dispatch: dispatch
        )
    }

    private func schedule(_ delay: Int64, _ block: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        nextId += 1
        let id = nextId
        timers.append(Timer(id: id, fireAt: now + delay, block: block))
        return { [weak self] in self?.timers.removeAll { $0.id == id } }
    }

    func advance(to time: Int64, fireTimers: Bool = true) {
        now = time
        guard fireTimers else { return }
        while let index = timers.indices.filter({ timers[$0].fireAt <= now }).min(by: { timers[$0].fireAt < timers[$1].fireAt }) {
            timers.remove(at: index).block()
        }
    }

    func fireAll() {
        while !timers.isEmpty {
            timers.removeFirst().block()
        }
    }
}

/// A bare queue with a settable gate; dispatch records the `n` of each payload.
@MainActor
private final class QueueProbe {
    var gate = HostedSendGate.ready
    private(set) var dispatched: [Int] = []
    private(set) var queue: HostedSendQueue!

    init(time: FakeTime) {
        queue = HostedSendQueue(
            environment: time.environment(),
            gate: { [weak self] in self?.gate ?? .ended },
            dispatch: { [weak self] payload in
                self?.dispatched.append(payload["n"] as? Int ?? -1)
                return .accepted
            }
        )
    }
}

@MainActor
private final class SendProbe {
    var renderers: [SendRenderer] = []
}

@MainActor
private final class SendModel: ObservableObject {
    @Published var shown = true
}

@MainActor
private final class SendRenderer: AdaptyHostedElementRenderer {
    private(set) var events: [String] = []
    private(set) var enabled: [Bool] = []
    private(set) var lastContext: AdaptyUICustomElementContext?
    private(set) var slot: (any AdaptySlotAttachment)?

    func attached(_ slot: any AdaptySlotAttachment, context: AdaptyUICustomElementContext, visibility _: AdaptySlotVisibility) {
        self.slot = slot
        record("attached", context)
    }

    func update(context: AdaptyUICustomElementContext) {
        record("update", context)
    }

    func offer(_: AdaptySlotOffer) {}

    func visibilityChanged(_: AdaptySlotVisibility) {}

    func disposed() {
        events.append("disposed")
    }

    private func record(_ event: String, _ context: AdaptyUICustomElementContext) {
        if event == "attached" { events.append(event) }
        enabled.append(context.isEnabled)
        lastContext = context
    }
}

/// A rendered flow: `v_stack` (ui_enabled = `stackEnabled`) > custom `rating:hero`
/// (ui_enabled = `ownEnabled`), claimed by a hosted composite. The script records every custom
/// element message as `"<custom_id>:<probe>"` in `globalThis.receipts`.
@MainActor
private final class SendFlow {
    let model = SendModel()
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let screen: VC.Screen
    let instance: VS.ScreenInstance
    private let probe = SendProbe()
    private var window: UIWindow!

    var renderers: [SendRenderer] { probe.renderers }
    var renderer: SendRenderer { renderers.last! }
    var attachment: HostedSlotAttachment { renderer.slot as! HostedSlotAttachment }

    private static let stackEnabled = VC.Variable(path: ["stackEnabled"], setter: nil, scope: .global, converter: nil)
    private static let ownEnabled = VC.Variable(path: ["ownEnabled"], setter: nil, scope: .global, converter: nil)

    private static let script = """
    function handleSDKEvent(event) { if (event.name === 'customElementMsg') { \
    globalThis.receipts = (globalThis.receipts || []).concat([event.element.id + ':' + event.payload.probe]); } }
    """

    init(environment: HostedSendEnvironment? = nil) throws {
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "screens": {
                "main": {
                  "content": {
                    "type": "v_stack",
                    "ui_enabled": { "var": "stackEnabled", "scope": "global" },
                    "content": [
                      {
                        "type": "custom", "custom_id": "hero", "custom_type": "rating",
                        "ui_enabled": { "var": "ownEnabled", "scope": "global" }
                      }
                    ]
                  }
                }
              },
              "scripts": [{ "type": "js", "content": "\(Self.script)" }]
            }
            """,
            configuration: .init(device: .phone)
        )
        let viewConfiguration = try schema.extractUIConfiguration(
            id: "hosted-send-test",
            withLocaleId: "en",
            envoriment: .hostedSendTest
        )
        let probe = probe
        let factory: AdaptyHostedFactory = {
            let renderer = SendRenderer()
            probe.renderers.append(renderer)
            return renderer
        }
        configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "hosted-send-test",
            viewConfiguration: viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil,
            customElementsResolver: AdaptyUIHostedElements(ordinary: nil) { type, _ in type == "rating" ? factory : nil }
        )
        screen = try #require(viewConfiguration.screens["main"])
        instance = VS.ScreenInstance(id: "screen-instance", navigatorId: "root", configuration: screen, contextPath: ["Screens", "main"])
        if let environment {
            configuration.customElementsViewModel.hostedElements.sendEnvironment = environment
        }
        try setStackEnabled(true)
        try setOwnEnabled(true)

        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = UIHostingController(rootView: SendRoot(model: model, flow: self))
        window.makeKeyAndVisible()
        window.rootViewController?.view.layoutIfNeeded()
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    /// Script receipts in order.
    var receipts: [String] {
        let path = "(globalThis.receipts || [])"
        let value = configuration.stateViewModel.stateHolder.current.debug(path: path)
        guard value.hasPrefix(path + ": "),
              let data = value.dropFirst(path.count + 2).data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [String]
        else { return ["<unreadable: \(value)>"] }
        return list
    }

    func setStackEnabled(_ value: Bool) throws {
        try configuration.stateViewModel.stateHolder.current.setValue(variable: Self.stackEnabled, value: value, screenInstance: instance)
    }

    func setOwnEnabled(_ value: Bool) throws {
        try configuration.stateViewModel.stateHolder.current.setValue(variable: Self.ownEnabled, value: value, screenInstance: instance)
    }

    /// Begins a binding and inserts the child, without `didMount`.
    func bindHeld() throws -> any AdaptySlotBinding {
        let child = UIView()
        let binding = try #require(attachment.beginBinding(child: child))
        binding.mountPoint.addSubview(child)
        return binding
    }

    func bindMounted() throws -> any AdaptySlotBinding {
        let binding = try bindHeld()
        binding.didMount()
        return binding
    }

    func waitUntil(sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async throws {
        window.rootViewController?.view.setNeedsLayout()
        window.rootViewController?.view.layoutIfNeeded()
        try await pollUntil(sourceLocation: sourceLocation, condition)
    }
}

private struct SendRoot: View {
    @ObservedObject var model: SendModel
    let flow: SendFlow

    var body: some View {
        let configuration = flow.configuration
        VStack(alignment: .leading, spacing: 0) {
            if model.shown {
                AdaptyUIElementView(flow.screen.content, screenHolderBuilder: { EmptyView() })
            }
        }
        .frame(width: 320, height: 200, alignment: .topLeading)
        .withElementPool(flow.screen.poolElements)
        .environmentObject(AdaptyUIEventBus())
        .withScreenInstance(flow.instance)
        .withCustomElementsHostWidth(320)
        .environmentObjects(
            stateViewModel: configuration.stateViewModel,
            flowViewModel: configuration.flowViewModel,
            productsViewModel: configuration.productsViewModel,
            tagResolverViewModel: configuration.tagResolverViewModel,
            timerViewModel: configuration.timerViewModel,
            screensViewModel: configuration.screensViewModel,
            assetsViewModel: configuration.assetsViewModel,
            customElementsViewModel: configuration.customElementsViewModel
        )
    }
}

private extension VC.EnvironmentConstants {
    static let hostedSendTest = Self(
        sdkVersion: "test",
        osName: "test",
        osVersion: "test",
        deviceModel: "test",
        appBundleId: nil,
        appVersion: nil,
        appBuild: nil,
        appCurrentLocale: nil,
        userLocales: [],
        userUses24HourClock: true,
        flow: .init(
            placementId: "test",
            variationId: "test",
            variationName: nil,
            abTestName: "test",
            name: "test",
            products: []
        )
    )
}

#endif
