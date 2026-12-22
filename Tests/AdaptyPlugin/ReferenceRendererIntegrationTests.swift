//
//  ReferenceRendererIntegrationTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) @testable import AdaptyPlugin
@testable import AdaptyUIBuilder
import Foundation
import SwiftUI
import Testing
import UIKit

/// Task 7: a `UILabel` reference renderer plays the wrapper's part over the real plugin session.
/// It asks for the list, sends and surrenders with wire JSON through the plugin's custom element router,
/// reads slot sets from the decoded change events, binds through the host's session and answers
/// offers with measured sizes. Flows are real UIBuilder renders whose script records custom element
/// messages. The router is this runtime's own (the process router is not swapped, so this suite does
/// not race `CustomElementRoutingTests`); the fallback flow holds the global resolver while it runs.
@Suite("Reference renderer integration through the plugin session", .serialized)
@MainActor
struct ReferenceRendererIntegrationTests {
    @Test("Host replaced: a send with the old handle is rejected and no script receives it")
    func staleSendReachesNoScript() async throws {
        let runtime = Runtime()
        defer { runtime.restore() }

        let hostA = try await FlowHost.make(runtime, title: "A")
        let rendererA = ReferenceRenderer(runtime, host: hostA)
        try await rendererA.start()
        try await hostA.waitUntil { rendererA.slots.count == 1 && hostA.attachment?.isReady == true }
        let keyA = try #require(rendererA.slots.values.first?.handle)
        let attachmentA = try #require(hostA.attachment)

        // B registers under the same view id: A is fenced.
        let hostB = try await FlowHost.make(runtime, title: "B")
        #expect(attachmentA.isRetired)

        let rendererB = ReferenceRenderer(runtime, host: hostB)
        try await rendererB.start()
        try await hostB.waitUntil { rendererB.slots.count == 1 && hostB.attachment?.isReady == true }
        let keyB = try #require(rendererB.slots.values.first?.handle)
        #expect(keyB != keyA)

        #expect(try rendererA.send(keyA, probe: "A") == false)
        await hostA.settle()
        #expect(hostA.receipts.isEmpty)
        #expect(hostB.receipts.isEmpty)

        // B's send through the plugin reaches B's script only.
        #expect(try rendererB.send(keyB, probe: "B") == true)
        #expect(hostB.receipts == ["r:B"])
        #expect(hostA.receipts.isEmpty)

        // The wrapper drops A; B stays the view id's host. After B's first list A's handle never comes back.
        hostA.drop()
        #expect(runtime.sessions.current(viewId: FlowHost.viewId) === hostB.session)
        let firstB = try #require(rendererA.sets.firstIndex { $0.slots.contains { $0.handle == keyB } })
        #expect(rendererA.sets[firstB...].allSatisfy { !$0.slots.contains { $0.handle == keyA } })
        #expect(rendererA.ignoredForeignSlots > 0)

        // The same on the wire, before any version filter, once a late event of A's close had its frame.
        try await nextFrame()
        await hostB.settle()
        let lists = runtime.events.lists
        let firstWireB = try #require(lists.firstIndex { $0.slots.contains { $0.handle == keyB } })
        #expect(lists[firstWireB...].allSatisfy { !$0.slots.contains { $0.handle == keyA } })
        hostB.drop()
    }

    @Test("A binding change re-renders under the same token: no new offer, no relayout")
    func bindingChangeWithoutResize() async throws {
        let runtime = Runtime()
        defer { runtime.restore() }
        let host = try await FlowHost.make(runtime, title: "Reviews")
        let renderer = ReferenceRenderer(runtime, host: host)
        try await renderer.start()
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
        let renderer = ReferenceRenderer(runtime, host: host)
        try await renderer.start()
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

    @Test("Delayed samples converge: every sample of the live lease updates the frame")
    func delayedSamplesConverge() async throws {
        let outcome = try await delayedSamples()
        // The frame follows the displayed child after every late commit.
        #expect(outcome.tracked == [true, true, true])
        #expect(outcome.relayouts == outcome.frameChanges)
    }

    @Test("A renderer surrender through the plugin shows the authored fallback once, in the same update")
    func surrenderShowsFallbackOnce() async throws {
        let markers = MarkerLog()
        let runtime = Runtime()
        defer { runtime.restore() }

        // The authored `cta` fallback is served by the global resolver.
        try await withGlobalResolver(FallbackResolver(markers: markers)) {
            let host = try await FlowHost.make(runtime, title: "Reviews", withFallback: true)
            let renderer = ReferenceRenderer(runtime, host: host)
            try await renderer.start()
            try await host.waitForSteadyState(renderer)
            try await host.waitUntil { host.usable == ["content:r"] }
            let attachment = try #require(host.attachment)
            let key = try #require(renderer.slots.values.first?.handle)
            let made = markers.made["cta:r", default: 0]

            // The wrapper's error boundary path; the hand-over is checked within the surrender's main-actor turn.
            #expect(try renderer.surrenderNow(key) == true)
            #expect(host.configuration.customElementsViewModel.hostedElements.isSurrendered(host.occurrence))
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

            // Latched: no new slot, a repeat is harmless, the retired handle sends nothing.
            #expect(try renderer.surrenderNow(key) == true)
            #expect(try renderer.send(key, probe: "late") == false)
            await host.settle()
            #expect(runtime.sessions.current(viewId: FlowHost.viewId)?.records().isEmpty == true)
            #expect(renderer.sets.last?.slots.isEmpty == true)
            #expect(markers.made["cta:r", default: 0] == made + 1)
            #expect(host.receipts.isEmpty)
            host.drop()
        }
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
    private func delayedSamples() async throws -> DelayedOutcome {
        let runtime = Runtime()
        defer { runtime.restore() }
        let host = try await FlowHost.make(runtime, title: "Verified reviews from buyers")
        let renderer = ReferenceRenderer(runtime, host: host)
        try await renderer.start()
        try await host.waitForSteadyState(renderer)
        let attachment = try #require(host.attachment)

        renderer.holdSamples = true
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

        // Final invariants.
        #expect(attachment.frame == last.size)
        #expect(host.slotSize == last.size)
        #expect(renderer.label?.frame.size == last.size)
        #expect(attachment.sizingModel.currentOffer?.token == last.token)
        #expect(attachment.sizingModel.lastSampleOffer?.token == last.token)
        // Bounded offers only: no ideal width may be confirmed.
        #expect(attachment.sizingModel.idealWidth == nil)
        #expect(renderer.record?.offer?.token == last.token)
        #expect(attachment.isReady && !attachment.isEnded)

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
/// their wire JSON and handed to every renderer.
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
    func call(_ method: String, _ args: [String: Any]) throws -> Any {
        var body = args
        body["method"] = method
        let data = try JSONSerialization.data(withJSONObject: body)
        let reply: AdaptyJsonData = switch method {
        case SlotWire.methodGet: router.currentSlots(try SlotWire.decode(SlotListRequestV1.self, from: data))
        case SlotWire.methodSend: router.send(try SlotWire.decode(SlotSendRequestV1.self, from: data))
        default: router.surrender(try SlotWire.decode(SlotSurrenderRequestV1.self, from: data))
        }
        return try Self.success(reply)
    }

    private static func success(_ reply: AdaptyJsonData) throws -> Any {
        let object = try #require(try JSONSerialization.jsonObject(with: reply) as? [String: Any])
        return try #require(object["success"], "error reply: \(object)")
    }
}

/// Plugin events as a wrapper receives them: serialized, then decoded with the wire codec.
private final class WireEvents: EventHandler, @unchecked Sendable {
    private let lock = NSLock()
    private var listeners: [@MainActor (SlotSetV1) -> Void] = []
    private var received: [SlotSetV1] = []
    private(set) var decodeFailures = 0

    /// Every decoded list in arrival order.
    var lists: [SlotSetV1] {
        lock.lock()
        defer { lock.unlock() }
        return received
    }

    func listen(_ listener: @escaping @MainActor (SlotSetV1) -> Void) {
        lock.lock()
        listeners.append(listener)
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
        let snapshot = decoded.snapshot
        lock.lock()
        received.append(snapshot)
        let listeners = listeners
        lock.unlock()
        if Thread.isMainThread {
            MainActor.assumeIsolated { listeners.forEach { $0(snapshot) } }
        } else {
            DispatchQueue.main.async { listeners.forEach { $0(snapshot) } }
        }
    }
}

// MARK: - Reference renderer

/// The wrapper's part, with a `UILabel` as the rendered child: one label per slot of the host's
/// own session, text from the projected context, measured under the offered max width and submitted
/// one main turn later (as a commit would), keyed by the offer token.
@MainActor
private final class ReferenceRenderer {
    struct Sample: Equatable {
        let handle: String
        let size: CGSize
        let token: Int64
    }

    final class Slot {
        let handle: String
        let label: UILabel
        let binding: any PluginElementBinding
        var measured: (token: Int64, contentVersion: Int64)?

        init(handle: String, label: UILabel, binding: any PluginElementBinding) {
            self.handle = handle
            self.label = label
            self.binding = binding
        }
    }

    private let runtime: Runtime
    private weak var host: FlowHost?

    /// Samples wait for `commitHeldSample()`.
    var holdSamples = false

    private(set) var applied: SlotSetV1?
    private(set) var sets: [SlotSetV1] = []
    private(set) var slots: [String: Slot] = [:]
    private(set) var held: [Sample] = []
    private(set) var submitted: [Sample] = []
    private(set) var textChanges = 0
    private(set) var ignoredForeignSlots = 0

    init(_ runtime: Runtime, host: FlowHost) {
        self.runtime = runtime
        self.host = host
    }

    /// The single slot's latest record.
    var record: SlotRecordV1? { applied?.slots.first { slots[$0.handle] != nil } }
    var label: UILabel? { slots.values.first?.label }

    func start() async throws {
        runtime.events.listen { [weak self] in self?.apply($0) }
        let reply = try runtime.call(SlotWire.methodGet, ["view_id": FlowHost.viewId])
        let data = try JSONSerialization.data(withJSONObject: reply)
        apply(try SlotWire.decode(SlotSetV1.self, from: data))
    }

    func send(_ handle: String, probe: String) throws -> Bool? {
        try runtime.call(SlotWire.methodSend, ["handle": handle, "payload": ["probe": probe]]) as? Bool
    }

    /// Surrender is answered synchronously by the router.
    func surrenderNow(_ handle: String) throws -> Bool? {
        try runtime.call(SlotWire.methodSurrender, ["handle": handle]) as? Bool
    }

    func commitHeldSample() {
        guard !held.isEmpty else { return }
        commit(held.removeFirst())
    }

    /// Ordered by version: an older or equal set never replaces the applied one.
    private func apply(_ set: SlotSetV1) {
        if let applied, set.version <= applied.version { return }
        applied = set
        sets.append(set)
        guard let session = host?.session else { return }
        let live = Set(set.slots.map(\.handle))
        for (handle, slot) in slots where !live.contains(handle) {
            slots[handle] = nil
            slot.binding.unbind()
        }
        for record in set.slots {
            let slot: Slot
            if let existing = slots[record.handle] {
                slot = existing
            } else {
                let label = Self.makeLabel(id: record.customId)
                // Another session's handle does not bind here.
                guard let binding = session.bind(record.handle, child: label) else {
                    ignoredForeignSlots += 1
                    continue
                }
                slot = Slot(handle: record.handle, label: label, binding: binding)
                slots[record.handle] = slot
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
        let sample = Sample(handle: slot.handle, size: size, token: offer.token)
        if holdSamples {
            held.append(sample)
        } else {
            DispatchQueue.main.async { [weak self] in self?.commit(sample) }
        }
    }

    /// The child takes the measured frame and the binding gets the sample, as a commit would.
    private func commit(_ sample: Sample) {
        guard let slot = slots[sample.handle] else { return }
        slot.label.frame = CGRect(origin: .zero, size: sample.size)
        slot.binding.submitMeasuredSize(sample.size, forOffer: sample.token)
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

/// One embedded flow host: it opens its session synchronously and loads a real UIBuilder
/// configuration with the session's resolver; the flow renders in its own window.
@MainActor
private final class FlowHost {
    static let viewId = "v1"
    static let types: Set<String> = ["review_card"]

    let model = HostModel()
    let session: HostedElementSession
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let screen: VC.Screen
    let instance: VS.ScreenInstance
    let window: UIWindow

    private static let rating = VC.Variable(path: ["rating"], setter: nil, scope: .global, converter: nil)

    private static let script = """
    function handleSDKEvent(event) { if (event.name === 'customElementMsg') { \
    globalThis.receipts = (globalThis.receipts || []).concat([event.element.id + ':' + event.payload.probe]); } }
    """

    /// With `withFallback`, the element gets the authored `cta` fallback.
    static func make(_ runtime: Runtime, title: String, withFallback: Bool = false) async throws -> FlowHost {
        let session = try #require(runtime.sessions.open(viewId: viewId, types: types) as? HostedElementSession)
        let loaded = try Self.load(title: title, withFallback: withFallback, resolver: session.resolver)
        return try FlowHost(session: session, loaded: loaded)
    }

    private struct Loaded {
        let configuration: AdaptyUIBuilder.FlowConfiguration
        let screen: VC.Screen
    }

    private static func load(
        title: String,
        withFallback: Bool,
        resolver: any AdaptyUICustomElementsResolver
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
        return try Loaded(configuration: configuration, screen: #require(viewConfiguration.screens["main"]))
    }

    private init(session: HostedElementSession, loaded: Loaded) throws {
        self.session = session
        configuration = loaded.configuration
        screen = loaded.screen
        instance = VS.ScreenInstance(id: "screen-instance", navigatorId: "root", configuration: screen, contextPath: ["Screens", "main"])
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        try setRating(4)
        window.rootViewController = UIHostingController(rootView: HostRoot(
            model: model,
            configuration: configuration,
            screen: screen,
            instance: instance
        ))
        window.makeKeyAndVisible()
        window.rootViewController?.view.layoutIfNeeded()
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    /// The wrapper drops the host view and closes its session.
    func drop() {
        session.close()
        window.isHidden = true
    }

    var occurrence: HostedElementOccurrence {
        HostedElementOccurrence(screenInstanceId: instance.id, navigatorId: "root", customType: "review_card", customId: "r")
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
    // Not the host itself: it holds the window, which would keep both alive.
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let screen: VC.Screen
    let instance: VS.ScreenInstance

    var body: some View {
        ProposingRoot(proposal: ProposedViewSize(width: model.width, height: 200)) {
            AdaptyUIElementView(screen.content, screenHolderBuilder: { EmptyView() })
        }
        .withElementPool(screen.poolElements)
        .environmentObject(AdaptyUIEventBus())
        .withScreenInstance(instance)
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

/// The global resolver of the fallback flow, serving only `cta`, the authored fallback.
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

/// Returns once a display frame came after this call; throws `PollTimeout` without one.
@MainActor
private func nextFrame() async throws {
    let fired = Box(false)
    let cancel = DisplayLinkFrameScheduler().postFrame { fired.value = true }
    defer { cancel() }
    try await pollUntil { fired.value }
}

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
