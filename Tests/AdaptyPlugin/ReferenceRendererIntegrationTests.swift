//
//  ReferenceRendererIntegrationTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) @testable import AdaptyPlugin
@_spi(AdaptyCustomElementsHosting) @testable import AdaptyUIBuilder
import Foundation
import SwiftUI
import Testing
import UIKit

/// Task 7: a `UILabel` reference renderer plays the wrapper's part over the real plugin session.
/// It subscribes, sends and surrenders with wire JSON through the plugin's custom element router,
/// reads slot sets from the decoded change events, binds through the host's session and answers
/// offers with measured sizes. Flows are real UIBuilder renders whose script records custom element
/// messages. The router is this runtime's own (the process router is not swapped, so this suite does
/// not race `CustomElementRoutingTests`); one test swaps the global resolver (as the hosted UIBuilder
/// suites do), the strict token flag is set only around synchronous submits.
@Suite("Reference renderer integration through the plugin session", .serialized)
@MainActor
struct ReferenceRendererIntegrationTests {
    @Test("Host replaced while a send waits for bind: A detached, receipts A=0 B=0; B's send gives B=1")
    func replacedHostPendingSendReachesNoScript() async throws {
        let runtime = Runtime()
        defer { runtime.restore() }

        let hostA = try await FlowHost.make(runtime, title: "A")
        let rendererA = ReferenceRenderer(runtime, host: hostA, subscriptionId: "sA")
        rendererA.holdMount = true
        try await rendererA.subscribe()
        try await hostA.waitUntil { rendererA.slots.count == 1 }
        let keyA = try #require(rendererA.slots.values.first?.key)
        let attachmentA = try #require(hostA.attachment)
        #expect(rendererA.heldMounts.count == 1)

        // A send through the plugin before A's bind is confirmed waits in A's queue.
        let replyA = Box<String?>(nil)
        let pendingA = Task { @MainActor in replyA.value = try await rendererA.send(keyA, probe: "A") }
        try await pollUntil { attachmentA.pendingSendCount == 1 }
        await hostA.settle()
        #expect(replyA.value == nil)
        // Still A's slot, not surrendered meanwhile (the readiness deadline is off in this suite).
        #expect(runtime.sessions.current(viewId: FlowHost.viewId)?.records().map(\.handle) == [keyA.handle])

        // B registers under the same view id: A is fenced and its pending send settles detached.
        let hostB = try await FlowHost.make(runtime, title: "B")
        try await pendingA.value
        #expect(replyA.value == AdaptySlotSendResult.detached.rawValue)
        #expect(attachmentA.isRetired && attachmentA.surrenderReason == nil)

        let rendererB = ReferenceRenderer(runtime, host: hostB, subscriptionId: "sB")
        try await rendererB.subscribe()
        try await hostB.waitUntil { rendererB.slots.count == 1 && hostB.attachment?.isReady == true }
        let keyB = try #require(rendererB.slots.values.first?.key)
        #expect(keyB.epoch > keyA.epoch)

        // A's bind is confirmed late: nothing reaches either script.
        rendererA.releaseHeldMounts()
        await hostA.settle()
        #expect(hostA.receipts.isEmpty)
        #expect(hostB.receipts.isEmpty)
        #expect(try await rendererA.send(keyA, probe: "A2") == AdaptySlotSendResult.detached.rawValue)

        // B's send through the plugin reaches B's script only.
        #expect(try await rendererB.send(keyB, probe: "B") == AdaptySlotSendResult.accepted.rawValue)
        #expect(hostB.receipts == ["r:B"])
        #expect(hostA.receipts.isEmpty)

        // The wrapper drops A; B stays the view id's host. A's subscriber never went back to A's epoch.
        hostA.drop()
        #expect(runtime.sessions.current(viewId: FlowHost.viewId) === hostB.setup.session)
        let firstB = try #require(rendererA.sets.firstIndex { $0.epoch == keyB.epoch })
        #expect(rendererA.sets[firstB...].allSatisfy { $0.epoch == keyB.epoch })
        #expect(rendererA.ignoredForeignSlots > 0)
        hostB.drop()
    }

    @Test("A binding change re-renders under the same token: no new offer, no relayout")
    func bindingChangeWithoutResize() async throws {
        let runtime = Runtime()
        defer { runtime.restore() }
        let host = try await FlowHost.make(runtime, title: "Reviews")
        let renderer = ReferenceRenderer(runtime, host: host, subscriptionId: "s1")
        try await renderer.subscribe()
        try await host.waitForSteadyState(renderer)

        let attachment = try #require(host.attachment)
        let record = try #require(renderer.record)
        let token = try #require(record.offer?.token)
        let frame = attachment.frame
        let slotSize = host.slotSize
        let generation = try #require(attachment.sizing?.generation)
        let samples = renderer.submitted.count
        #expect(renderer.label?.text == "Reviews ★4")

        try host.setRating(5)
        try await host.waitUntil {
            renderer.record?.contentVersion == record.contentVersion + 1 && renderer.submitted.count == samples + 1
        }
        await host.settle()

        let updated = try #require(renderer.record)
        #expect(updated.context.bindings["rating"] == .number(5))
        #expect(renderer.label?.text == "Reviews ★5")
        #expect(updated.offer?.token == token)
        #expect(renderer.submitted.last?.token == token)
        #expect(renderer.submitted.last?.size == frame)
        #expect(attachment.frame == frame)
        #expect(host.slotSize == slotSize)
        #expect(attachment.sizing?.generation == generation)
        #expect(attachment.sizingModel.currentOffer?.token == token)
    }

    @Test("A resize renews the token and the frame; the content version does not move")
    func resizeWithoutContentChange() async throws {
        let runtime = Runtime()
        defer { runtime.restore() }
        let host = try await FlowHost.make(runtime, title: "Verified reviews from buyers")
        let renderer = ReferenceRenderer(runtime, host: host, subscriptionId: "s1")
        try await renderer.subscribe()
        try await host.waitForSteadyState(renderer)

        let attachment = try #require(host.attachment)
        let record = try #require(renderer.record)
        let token = try #require(record.offer?.token)
        let before = try #require(attachment.frame)
        let generation = try #require(attachment.sizing?.generation)
        let texts = renderer.textChanges

        host.model.width = 120
        try await host.waitUntil {
            guard let offer = renderer.record?.offer, offer.token > token, offer.maxWidth == 120,
                  let last = renderer.submitted.last, last.token == offer.token
            else { return false }
            return host.slotSize == last.size
        }
        await host.settle()

        let updated = try #require(renderer.record)
        let after = try #require(renderer.submitted.last?.size)
        #expect(updated.contentVersion == record.contentVersion)
        #expect(renderer.textChanges == texts)
        #expect(updated.offer?.token == token + 1)
        #expect(after.width <= 120 && after.height > before.height)
        #expect(attachment.frame == after)
        #expect(host.slotSize == after)
        #expect(renderer.label?.frame.size == after)
        #expect((attachment.sizing?.generation ?? 0) > generation)
    }

    @Test("Delayed samples converge (default, Rev 11): every sample of the live lease updates the frame")
    func delayedSamplesConvergeDefault() async throws {
        let outcome = try await delayedSamples(strict: false)
        // The frame follows the displayed child after every late commit.
        #expect(outcome.tracked == [true, true, true])
        #expect(outcome.relayouts == outcome.frameChanges)
        print("T7 delayedSamples default: relayouts=\(outcome.relayouts) tracked=\(outcome.tracked)")
    }

    @Test("Delayed samples converge (strict experiment): same final invariants, old tokens dropped")
    func delayedSamplesConvergeStrict() async throws {
        let outcome = try await delayedSamples(strict: true)
        // Old-token commits are dropped: the slot keeps the stale frame while the child already shows the new one.
        #expect(outcome.tracked == outcome.held.indices.map { $0 == outcome.held.count - 1 || outcome.held[$0] == outcome.first })
        #expect(outcome.relayouts == (outcome.held.last == outcome.first ? 0 : 1))
        print("T7 delayedSamples strict: relayouts=\(outcome.relayouts) tracked=\(outcome.tracked)")
    }

    @Test("A renderer surrender through the plugin shows the authored fallback once, in the same update")
    func surrenderShowsFallbackOnce() async throws {
        let markers = MarkerLog()
        let fallbackResolver = FallbackResolver(markers: markers)
        let saved = AdaptyUIBuilder.customElementsResolver
        AdaptyUIBuilder.setCustomElementsResolver(fallbackResolver)
        // Restore only our own: hosted UIBuilder suites swap the global resolver too.
        defer { if (AdaptyUIBuilder.customElementsResolver as AnyObject?) === fallbackResolver { AdaptyUIBuilder.setCustomElementsResolver(saved) } }
        let runtime = Runtime()
        defer { runtime.restore() }

        let host = try await FlowHost.make(runtime, title: "Reviews", withFallback: true)
        let renderer = ReferenceRenderer(runtime, host: host, subscriptionId: "s1")
        try await renderer.subscribe()
        try await host.waitForSteadyState(renderer)
        try await host.waitUntil { host.usable == ["content:r"] }
        let attachment = try #require(host.attachment)
        let key = try #require(renderer.slots.values.first?.key)
        let made = markers.made["cta:r", default: 0]

        // The wrapper's error boundary path. Hosted UIBuilder suites swap the global resolver across
        // suspensions: ours is installed again and the hand-over checked within one main-actor turn.
        AdaptyUIBuilder.setCustomElementsResolver(fallbackResolver)
        #expect(try renderer.surrenderNow(key) == true)
        #expect(attachment.surrenderReason == .rendererFailed)
        host.layoutIfNeeded()
        #expect(host.usable == ["cta:r"])
        #expect(markers.made["cta:r", default: 0] == made + 1)
        let fallbackFrame = host.frameInWindow("cta:r")

        try await host.waitUntil { renderer.record == nil && renderer.sets.last?.slots.isEmpty == true }
        try await host.waitUntil { attachment.isDisposed }
        await host.settle()
        #expect(markers.made["cta:r", default: 0] == made + 1)
        #expect(host.usable == ["cta:r"])
        #expect(host.frameInWindow("cta:r") == fallbackFrame)

        // Latched: no new slot, a repeat is not applied, the retired handle sends nothing.
        #expect(try renderer.surrenderNow(key) == false)
        #expect(try await renderer.send(key, probe: "late") == AdaptySlotSendResult.detached.rawValue)
        await host.settle()
        #expect(runtime.sessions.current(viewId: FlowHost.viewId)?.records().isEmpty == true)
        #expect(renderer.sets.last?.slots.isEmpty == true)
        #expect(markers.made["cta:r", default: 0] == made + 1)
        #expect(host.receipts.isEmpty)
        host.drop()
    }

    // MARK: - Delayed samples

    private struct DelayedOutcome {
        let relayouts: Int
        /// The frame the slot had before the late commits, then each held sample.
        let first: CGSize
        let held: [CGSize]
        let tracked: [Bool]

        /// Frame changes the default mode applies: one per sample that differs from the previous frame.
        var frameChanges: Int {
            zip([first] + held, held).filter { $0 != $1 }.count
        }
    }

    /// t1 is answered at once (ready); t2…t4 come from three resizes and their samples are held,
    /// then committed in order, one main turn apart. Final invariants are asserted here.
    private func delayedSamples(strict: Bool) async throws -> DelayedOutcome {
        let runtime = Runtime()
        defer { runtime.restore() }
        let host = try await FlowHost.make(runtime, title: "Verified reviews from buyers")
        let renderer = ReferenceRenderer(runtime, host: host, subscriptionId: "s1")
        try await renderer.subscribe()
        try await host.waitForSteadyState(renderer)
        let attachment = try #require(host.attachment)

        renderer.holdSamples = true
        renderer.strictSamples = strict
        for (index, width) in [200, 140, 100].enumerated() {
            host.model.width = CGFloat(width)
            try await host.waitUntil { renderer.held.count == index + 1 }
        }
        let held = renderer.held
        let first = try #require(renderer.submitted.last?.size)
        let base = try #require(renderer.submitted.last?.token)
        #expect(held.map(\.token) == [base + 1, base + 2, base + 3])
        #expect(attachment.sizingModel.currentOffer?.token == base + 3)
        #expect(attachment.frame == first)

        let generation = try #require(attachment.sizing?.generation)
        var tracked: [Bool] = []
        for _ in held {
            renderer.commitHeldSample()
            await host.settle(frames: 3)
            tracked.append(attachment.frame == renderer.label?.frame.size)
        }
        let last = try #require(held.last)
        try await host.waitUntil { host.slotSize == last.size }
        await host.settle()
        let relayouts = (attachment.sizing?.generation ?? 0) - generation

        // Final invariants, the same in both modes.
        #expect(attachment.frame == last.size)
        #expect(host.slotSize == last.size)
        #expect(renderer.label?.frame.size == last.size)
        #expect(attachment.sizingModel.currentOffer?.token == last.token)
        #expect(attachment.sizingModel.lastSampleOffer?.token == last.token)
        // Bounded offers only: no ideal width may be confirmed.
        #expect(attachment.sizingModel.idealWidth == nil)
        #expect(renderer.record?.offer?.token == last.token)
        #expect(attachment.isReady && attachment.surrenderReason == nil)

        host.drop()
        return DelayedOutcome(relayouts: relayouts, first: first, held: held.map(\.size), tracked: tracked)
    }
}

// MARK: - Runtime

@MainActor
private final class Box<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

/// The plugin runtime under test: a fresh session registry behind its own custom element router
/// (what `AdaptyPlugin.execute` reaches through the process router), change events decoded from
/// their wire JSON and handed to the subscription that asked for them.
@MainActor
private final class Runtime {
    let events = WireEvents()
    let sessions: HostedElementSessions
    let router: CustomElementRouter

    init() {
        sessions = HostedElementSessions()
        router = CustomElementRouter(sessions: sessions, eventHandler: events)
    }

    func restore() {
        sessions.closeRuntime()
    }

    /// A request as wire JSON, decoded with the request DTO, routed, and the reply's `success` read back.
    func call(_ method: String, _ args: [String: Any]) async throws -> [String: Any] {
        var body = args
        body["method"] = method
        let data = try JSONSerialization.data(withJSONObject: body)
        let reply: AdaptyJsonData = switch method {
        case SlotWire.methodSubscribe: router.subscribe(try SlotWire.decode(SlotSubscribeRequestV1.self, from: data))
        case SlotWire.methodSend: await router.send(try SlotWire.decode(SlotSendRequestV1.self, from: data))
        case SlotWire.methodSurrender: router.surrender(try SlotWire.decode(SlotSurrenderRequestV1.self, from: data))
        default: router.unsubscribe(try SlotWire.decode(SlotUnsubscribeRequestV1.self, from: data))
        }
        return try Self.success(reply)
    }

    func surrender(_ args: [String: Any]) throws -> [String: Any] {
        var body = args
        body["method"] = SlotWire.methodSurrender
        let data = try JSONSerialization.data(withJSONObject: body)
        return try Self.success(router.surrender(SlotWire.decode(SlotSurrenderRequestV1.self, from: data)))
    }

    private static func success(_ reply: AdaptyJsonData) throws -> [String: Any] {
        let object = try #require(try JSONSerialization.jsonObject(with: reply) as? [String: Any])
        return try #require(object["success"] as? [String: Any], "error reply: \(object)")
    }
}

/// Plugin events as a wrapper receives them: serialized, then decoded with the wire codec.
private final class WireEvents: EventHandler, @unchecked Sendable {
    private let lock = NSLock()
    private var listeners: [String: @MainActor (SlotSetV1) -> Void] = [:]
    private(set) var decodeFailures = 0

    func listen(_ subscriptionId: String, _ listener: @escaping @MainActor (SlotSetV1) -> Void) {
        lock.lock()
        listeners[subscriptionId] = listener
        lock.unlock()
    }

    func handle(event: AdaptyPluginEvent) {
        guard event.id == SlotWire.eventChanged else { return }
        let decoded: SlotSetChangedEventV1
        do {
            decoded = try SlotWire.decode(SlotSetChangedEventV1.self, from: event.asAdaptyJsonData)
        } catch {
            lock.lock()
            decodeFailures += 1
            lock.unlock()
            return
        }
        lock.lock()
        let listener = listeners[decoded.subscriptionId]
        lock.unlock()
        guard let listener else { return }
        let snapshot = decoded.snapshot
        if Thread.isMainThread {
            MainActor.assumeIsolated { listener(snapshot) }
        } else {
            DispatchQueue.main.async { listener(snapshot) }
        }
    }
}

// MARK: - Reference renderer

/// The wrapper's part, with a `UILabel` as the rendered child: one label per slot of the host's
/// own epoch, text from the projected context, measured under the offered max width and submitted
/// one main turn later (as a commit would), keyed by the offer token.
@MainActor
private final class ReferenceRenderer {
    struct Sample: Equatable {
        let key: SlotKey
        let size: CGSize
        let token: Int64
    }

    final class Slot {
        let key: SlotKey
        let label: UILabel
        let binding: any AdaptySlotBinding
        var measured: (token: Int64, contentVersion: Int64)?

        init(key: SlotKey, label: UILabel, binding: any AdaptySlotBinding) {
            self.key = key
            self.label = label
            self.binding = binding
        }
    }

    private let runtime: Runtime
    private weak var host: FlowHost?
    let subscriptionId: String

    /// Binds without `didMount`; `releaseHeldMounts()` confirms later.
    var holdMount = false
    /// Samples wait for `commitHeldSample()`.
    var holdSamples = false
    /// Commits apply under the strict token experiment. The flag is process-wide and other suites
    /// submit old tokens, so it is set only for the synchronous submit, never across a suspension.
    var strictSamples: Bool?

    private(set) var applied: SlotSetV1?
    private(set) var sets: [SlotSetV1] = []
    private(set) var slots: [String: Slot] = [:]
    private(set) var heldMounts: [any AdaptySlotBinding] = []
    private(set) var held: [Sample] = []
    private(set) var submitted: [Sample] = []
    private(set) var textChanges = 0
    private(set) var ignoredForeignSlots = 0

    init(_ runtime: Runtime, host: FlowHost, subscriptionId: String) {
        self.runtime = runtime
        self.host = host
        self.subscriptionId = subscriptionId
    }

    /// The single slot's latest record.
    var record: SlotRecordV1? { applied?.slots.first { slots[$0.handle] != nil } }
    var label: UILabel? { slots.values.first?.label }

    func subscribe() async throws {
        runtime.events.listen(subscriptionId) { [weak self] in self?.apply($0) }
        let reply = try await runtime.call(SlotWire.methodSubscribe, ["view_id": FlowHost.viewId, "subscription_id": subscriptionId])
        let data = try JSONSerialization.data(withJSONObject: reply)
        apply(try SlotWire.decode(SlotSubscribeReplyV1.self, from: data).snapshot)
    }

    func send(_ key: SlotKey, probe: String) async throws -> String? {
        let reply = try await runtime.call(SlotWire.methodSend, [
            "view_id": FlowHost.viewId, "epoch": key.epoch, "handle": key.handle, "payload": ["probe": probe],
        ])
        return reply["status"] as? String
    }

    /// Surrender is answered synchronously by the router.
    func surrenderNow(_ key: SlotKey) throws -> Bool? {
        let reply = try runtime.surrender([
            "view_id": FlowHost.viewId, "epoch": key.epoch, "handle": key.handle, "reason": AdaptySlotFailure.rendererFailed.rawValue,
        ])
        return reply["applied"] as? Bool
    }

    func releaseHeldMounts() {
        let bindings = heldMounts
        heldMounts = []
        bindings.forEach { $0.didMount() }
    }

    func commitHeldSample() {
        guard !held.isEmpty else { return }
        commit(held.removeFirst())
    }

    /// Ordered by (epoch, version): an older or equal set never replaces the applied one.
    private func apply(_ set: SlotSetV1) {
        if let applied, !set.supersedes(applied) { return }
        applied = set
        sets.append(set)
        guard let session = host?.setup.session, set.epoch == session.epoch else {
            ignoredForeignSlots += set.slots.count
            return
        }
        let live = Set(set.slots.map(\.handle))
        for (handle, slot) in slots where !live.contains(handle) {
            slots[handle] = nil
            slot.binding.releaseBinding()
            slot.label.removeFromSuperview()
        }
        for record in set.slots {
            let key = SlotKey(epoch: session.epoch, handle: record.handle)
            let slot: Slot
            if let existing = slots[record.handle] {
                slot = existing
            } else {
                let label = Self.makeLabel(id: record.customId)
                guard let binding = session.beginBinding(key, child: label) else { continue }
                binding.mountPoint.addSubview(label)
                slot = Slot(key: key, label: label, binding: binding)
                slots[record.handle] = slot
                if holdMount { heldMounts.append(binding) } else { binding.didMount() }
            }
            render(record, in: slot)
        }
    }

    private func render(_ record: SlotRecordV1, in slot: Slot) {
        let text = Self.text(record.context)
        if slot.label.text != text {
            if slot.label.text != nil { textChanges += 1 }
            slot.label.text = text
        }
        guard let offer = record.offer else { return }
        if let measured = slot.measured, measured.token == offer.token, measured.contentVersion == record.contentVersion { return }
        slot.measured = (offer.token, record.contentVersion)
        let cap = offer.maxWidth.map { CGFloat($0) } ?? .greatestFiniteMagnitude
        let fitted = slot.label.sizeThatFits(CGSize(width: cap, height: .greatestFiniteMagnitude))
        let size = CGSize(width: min(fitted.width.rounded(.up), cap), height: fitted.height.rounded(.up))
        let sample = Sample(key: slot.key, size: size, token: offer.token)
        if holdSamples {
            held.append(sample)
        } else {
            DispatchQueue.main.async { [weak self] in self?.commit(sample) }
        }
    }

    /// The child takes the measured frame and the lease gets the sample, as a commit would.
    private func commit(_ sample: Sample) {
        guard let slot = slots[sample.key.handle], slot.key == sample.key else { return }
        slot.label.frame = CGRect(origin: .zero, size: sample.size)
        if let strictSamples {
            let saved = HostedSizingExperiments.strictTokenAcceptance
            HostedSizingExperiments.strictTokenAcceptance = strictSamples
            slot.binding.submitMeasuredSize(sample.size, forOffer: sample.token)
            HostedSizingExperiments.strictTokenAcceptance = saved
        } else {
            slot.binding.submitMeasuredSize(sample.size, forOffer: sample.token)
        }
        submitted.append(sample)
    }

    private static func makeLabel(id: String) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        // Tabular digits: a rating change keeps the width.
        label.font = .monospacedDigitSystemFont(ofSize: 17, weight: .regular)
        label.accessibilityIdentifier = "content:\(id)"
        label.isAccessibilityElement = true
        label.isUserInteractionEnabled = true
        return label
    }

    private static func text(_ context: SlotContextV1) -> String {
        let title = (context.strings["title"] ?? nil) ?? ""
        guard case let .number(rating)? = context.bindings["rating"] else { return title }
        return "\(title) ★\(Int(rating))"
    }
}

// MARK: - Flow host

@MainActor
private final class HostModel: ObservableObject {
    @Published var width: CGFloat = 320
}

/// One embedded flow host: its setup owner opens the session synchronously and loads a real
/// UIBuilder configuration with the session's resolver; the flow renders in its own window.
@MainActor
private final class FlowHost {
    static let viewId = "v1"
    static let types: Set<String> = ["review_card"]

    let model = HostModel()
    let setup: AdaptyPluginFlowSetup
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let screen: VC.Screen
    let instance: VS.ScreenInstance
    let window: UIWindow

    private static let rating = VC.Variable(path: ["rating"], setter: nil, scope: .global, converter: nil)

    private static let script = """
    function handleSDKEvent(event) { if (event.name === 'customElementMsg') { \
    globalThis.receipts = (globalThis.receipts || []).concat([event.element.id + ':' + event.payload.probe]); } }
    """

    static func make(_ runtime: Runtime, title: String, withFallback: Bool = false) async throws -> FlowHost {
        let setup = AdaptyPluginFlowSetup(sessions: runtime.sessions)
        let ticket = setup.begin(viewId: viewId, types: types, protocol: SlotWire.protocolVersion)
        #expect(setup.session != nil)
        let loaded = try #require(try await setup.load(
            ticket: ticket,
            isHostCurrent: { true },
            load: { resolver in try Self.load(title: title, withFallback: withFallback, resolver: resolver) },
            release: { $0.configuration.customElementsViewModel.releaseHostedElements() }
        ))
        return try FlowHost(setup: setup, loaded: loaded)
    }

    private struct Loaded {
        let configuration: AdaptyUIBuilder.FlowConfiguration
        let screen: VC.Screen
    }

    private static func load(
        title: String,
        withFallback: Bool,
        resolver: (any AdaptyUICustomElementsResolver)?
    ) throws -> Loaded {
        let fallback = withFallback ? #", "fallback": {"type": "custom", "custom_id": "r", "custom_type": "cta"}"# : ""
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "screens": {
                "main": {
                  "content": {
                    "type": "custom", "custom_id": "r", "custom_type": "review_card",
                    "strings": { "title": "title" },
                    "bindings": { "rating": { "var": "rating", "scope": "global" } }\(fallback)
                  }
                }
              },
              "localizations": [{ "id": "en", "strings": [{ "id": "title", "value": ["\(title)"] }] }],
              "scripts": [{ "type": "js", "content": "\(script)" }]
            }
            """,
            configuration: .init(device: .phone)
        )
        let viewConfiguration = try schema.extractUIConfiguration(
            id: "reference-renderer-test",
            withLocaleId: "en",
            envoriment: .referenceRendererTest
        )
        let configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "reference-renderer-test",
            viewConfiguration: viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil,
            customElementsResolver: resolver
        )
        // The 3 s readiness deadline is Task 3d's; here it must not race the waits.
        configuration.customElementsViewModel.hostedElements.deadlineSchedule = { _, _ in {} }
        return try Loaded(configuration: configuration, screen: #require(viewConfiguration.screens["main"]))
    }

    private init(setup: AdaptyPluginFlowSetup, loaded: Loaded) throws {
        self.setup = setup
        configuration = loaded.configuration
        screen = loaded.screen
        instance = VS.ScreenInstance(id: "screen-instance", navigatorId: "root", configuration: screen, contextPath: ["Screens", "main"])
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        try setRating(4)
        window.rootViewController = UIHostingController(rootView: HostRoot(model: model, host: self))
        window.makeKeyAndVisible()
        window.rootViewController?.view.layoutIfNeeded()
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    /// The wrapper drops the host view: the setup ends (session closed, hosted elements released).
    func drop() {
        setup.end()
        window.isHidden = true
    }

    var occurrence: HostedElementOccurrence {
        HostedElementOccurrence(screenInstanceId: instance.id, customType: "review_card", customId: "r")
    }

    var attachment: HostedSlotAttachment? {
        configuration.customElementsViewModel.hostedElements.peek(occurrence)
    }

    /// Size SwiftUI gave the slot.
    var slotSize: CGSize? { attachment?.container.superview?.bounds.size }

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

    func setRating(_ value: Double) throws {
        try configuration.stateViewModel.stateHolder.current.setValue(variable: Self.rating, value: value, screenInstance: instance)
    }

    func layoutIfNeeded() {
        window.rootViewController?.view.layoutIfNeeded()
    }

    func waitUntil(sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async throws {
        try await pollUntil(sourceLocation: sourceLocation) {
            window.rootViewController?.view.setNeedsLayout()
            window.rootViewController?.view.layoutIfNeeded()
            return condition()
        }
    }

    /// Ready, measured for the current offer and laid out at the sample.
    func waitForSteadyState(_ renderer: ReferenceRenderer, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await waitUntil(sourceLocation: sourceLocation) {
            guard let attachment, attachment.isReady,
                  let token = attachment.sizingModel.currentOffer?.token,
                  let last = renderer.submitted.last, last.token == token
            else { return false }
            return renderer.record?.offer?.token == token && slotSize == last.size
        }
        await settle()
    }

    /// Lets display frames, the main queue and layout passes run.
    func settle(frames: Int = 5) async {
        for _ in 0 ..< frames {
            window.rootViewController?.view.setNeedsLayout()
            window.rootViewController?.view.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    // MARK: Usable subtrees

    /// Identifiers of the marked views a user can see, touch and reach with accessibility, sorted.
    var usable: [String] {
        allViews(in: window).compactMap { view in
            guard let id = view.accessibilityIdentifier, isUsable(view) else { return nil }
            return id
        }.sorted()
    }

    func frameInWindow(_ identifier: String) -> CGRect? {
        allViews(in: window).first { $0.accessibilityIdentifier == identifier }.map { $0.convert($0.bounds, to: window) }
    }

    private func allViews(in root: UIView) -> [UIView] {
        [root] + root.subviews.flatMap { allViews(in: $0) }
    }

    private func isUsable(_ view: UIView) -> Bool {
        guard view.window === window else { return false }
        var rect = view.convert(view.bounds, to: window)
        var current: UIView? = view
        while let node = current {
            if node.isHidden || node.alpha < 0.01 || node.accessibilityElementsHidden || !node.isUserInteractionEnabled {
                return false
            }
            if node !== view, node.clipsToBounds {
                rect = rect.intersection(node.convert(node.bounds, to: window))
            }
            current = node.superview
        }
        rect = rect.intersection(window.bounds)
        return !rect.isNull && rect.width > 0 && rect.height > 0
    }
}

private struct HostRoot: View {
    @ObservedObject var model: HostModel
    let host: FlowHost

    var body: some View {
        let configuration = host.configuration
        ProposingRoot(proposal: ProposedViewSize(width: model.width, height: 200)) {
            AdaptyUIElementView(host.screen.content, screenHolderBuilder: { EmptyView() })
        }
        .withElementPool(host.screen.poolElements)
        .environmentObject(AdaptyUIEventBus())
        .withScreenInstance(host.instance)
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
        .frame(width: 400, height: 400, alignment: .topLeading)
        .background(Color.white)
        .ignoresSafeArea()
    }
}

/// Proposes `proposal` and places the content at the origin with it (a `ZStack` would echo the
/// element's hugged width back as the next offer).
private struct ProposingRoot: Layout {
    let proposal: ProposedViewSize

    func sizeThatFits(proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
    }
}

// MARK: - Authored fallback

@MainActor
private final class MarkerLog {
    var made: [String: Int] = [:]
}

private struct MarkerView: UIViewRepresentable {
    let identifier: String
    let markers: MarkerLog

    func makeUIView(context _: Context) -> UIButton {
        MainActor.assumeIsolated { markers.made[identifier, default: 0] += 1 }
        let button = UIButton(type: .system)
        button.setTitle(identifier, for: .normal)
        button.accessibilityIdentifier = identifier
        return button
    }

    func updateUIView(_: UIButton, context _: Context) {}
}

/// Global resolver serving only `cta`, the authored fallback; the session's composite has no
/// ordinary resolver, so it reaches this one at lookup time.
@MainActor
private final class FallbackResolver: AdaptyUICustomElementsResolver {
    let markers: MarkerLog

    init(markers: MarkerLog) {
        self.markers = markers
    }

    func view(forType type: String, id: String, context _: AdaptyUICustomElementContext) -> AnyView? {
        guard type == "cta" else { return nil }
        return AnyView(MarkerView(identifier: "\(type):\(id)", markers: markers).frame(width: 100, height: 30))
    }
}

// MARK: - Polling

@MainActor
private func pollUntil(
    timeout: Duration = .seconds(5),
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

private extension VC.EnvironmentConstants {
    static let referenceRendererTest = Self(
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
