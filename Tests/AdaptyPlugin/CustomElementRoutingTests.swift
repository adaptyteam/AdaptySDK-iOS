//
//  CustomElementRoutingTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) @testable import AdaptyPlugin
@_spi(AdaptyCustomElementsHosting) @testable import AdaptyUIBuilder
import Foundation
import SwiftUI
import Testing
import UIKit

/// Custom element requests through the ordered plugin entry, the change event, the setup owner
/// and the late paths of a real UIBuilder registry. Swaps the process router, hence serialized.
@Suite("Plugin custom element routing", .serialized)
@MainActor
struct CustomElementRoutingTests {
    // MARK: - Requests

    @Test("subscribe routes and returns the fixture shape, epoch written as null")
    func subscribeRoutesAndReturnsTheFixtureShape() async throws {
        let harness = try Harness()
        defer { harness.restore() }

        let (response, raw) = try harness.callFixture("subscribe-no-host.json")
        expectJSONEqual(try Fixtures.response("subscribe-no-host.json"), response, "subscribe reply")
        #expect(raw.contains(#""epoch":null"#))
        #expect(harness.sessions.subscriptionCount == 1)

        // RN passes the method next to arguments without it.
        let again = try harness.call(SlotWire.methodSubscribe, ["view_id": "v1", "subscription_id": "s1"])
        expectJSONEqual(try Fixtures.response("subscribe-no-host.json"), again, "re-subscribe reply")
        #expect(harness.sessions.subscriptionCount == 1)
        #expect(harness.frames.posted == 0)

        // With a host, the reply carries the newest set, an unpublished change included.
        let session = try harness.open()
        _ = try harness.attach(session, FakeAttachment())
        let newest = try #require(try harness.call(SlotWire.methodSubscribe, ["view_id": "v1", "subscription_id": "s2"]) as? [String: Any])
        let success = try #require(newest["success"] as? [String: Any])
        let snapshot = try #require(success["snapshot"] as? [String: Any])
        #expect(success["subscription_id"] as? String == "s2")
        #expect(snapshot["epoch"] as? Int == 1 && snapshot["version"] as? Int == 1)
        #expect((snapshot["slots"] as? [Any])?.count == 1)
    }

    @Test("unsubscribe routes and returns the fixture shape; repeating it is harmless")
    func unsubscribeRoutesAndReturnsTheFixtureShape() async throws {
        let harness = try Harness()
        defer { harness.restore() }

        _ = try harness.callFixture("subscribe-no-host.json")
        let session = try harness.open()
        harness.frames.tick()
        #expect(harness.handler.events.count == 1)

        let (response, _) = try harness.callFixture("unsubscribe.json")
        expectJSONEqual(try Fixtures.response("unsubscribe.json"), response, "unsubscribe reply")
        #expect(harness.sessions.subscriptionCount == 0)
        let (repeated, _) = try harness.callFixture("unsubscribe.json")
        expectJSONEqual(try Fixtures.response("unsubscribe.json"), repeated, "repeated unsubscribe reply")

        // No event after unsubscribe.
        _ = try harness.attach(session, FakeAttachment())
        harness.frames.tick()
        #expect(harness.handler.events.count == 1)
    }

    @Test("send routes to the attachment and replies in the fixture shape")
    func sendRoutesAndReturnsTheFixtureShape() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let session = try harness.open()
        #expect(session.epoch == 1)
        let attachment = FakeAttachment()
        let renderer = try harness.attach(session, attachment)
        #expect(renderer.handle == "h1")

        let (response, _) = try harness.callFixture("send-accepted.json")
        expectJSONEqual(try Fixtures.response("send-accepted.json"), response, "accepted")

        // The payload reaches the attachment as plain JSON, the null kept.
        let payload = try #require(attachment.sent.first)
        #expect(attachment.sent.count == 1)
        #expect(JSONSerialization.isValidJSONObject(payload))
        #expect(payload["action"] as? String == "like")
        #expect(payload["count"] as? Int == 1)
        let meta = try #require(payload["meta"] as? [String: any Sendable])
        #expect(meta["source"] is NSNull)

        // The attachment's refusal is the reply.
        attachment.accepts = false
        let (rejected, _) = try harness.callFixture("send-rejected.json")
        expectJSONEqual(try Fixtures.response("send-rejected.json"), rejected, "rejected")
    }

    @Test("a send without a current session or with a stale key is rejected")
    func sendWithoutSessionOrStaleKeyIsRejected() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let rejected = try Fixtures.response("send-rejected.json")

        // No host for the view yet.
        let (noHost, _) = try harness.callFixture("send-rejected.json")
        expectJSONEqual(rejected, noHost, "no host")
        #expect(harness.sessions.routeCount == 0)

        let a = try harness.open()
        let attachment = FakeAttachment()
        _ = try harness.attach(a, attachment)

        // Another epoch, another handle.
        var request = try #require(Fixtures.request("send-rejected.json") as? [String: Any])
        request["epoch"] = 2
        expectJSONEqual(rejected, try harness.call(SlotWire.methodSend, request), "stale epoch")
        request["epoch"] = 1
        request["handle"] = "h2"
        expectJSONEqual(rejected, try harness.call(SlotWire.methodSend, request), "unknown handle")

        // A closed host.
        a.close()
        let (closed, _) = try harness.callFixture("send-rejected.json")
        expectJSONEqual(rejected, closed, "closed host")
        #expect(attachment.sent.isEmpty)
    }

    @Test("surrender is idempotent: a stale key is also true, the attachment surrenders once")
    func surrenderIsIdempotent() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let expected = try Fixtures.response("surrender.json")

        let (noHost, _) = try harness.callFixture("surrender.json")
        expectJSONEqual(expected, noHost, "no host")

        let session = try harness.open()
        let attachment = FakeAttachment()
        _ = try harness.attach(session, attachment)

        let (first, _) = try harness.callFixture("surrender.json")
        expectJSONEqual(expected, first, "first surrender")
        #expect(session.records().isEmpty)
        let (repeated, _) = try harness.callFixture("surrender.json")
        expectJSONEqual(expected, repeated, "repeated surrender")
        #expect(attachment.surrenderCount == 1)
    }

    @Test("the ordered entry preserves the call order up to the flow script")
    func orderedEntryPreservesCallOrder() throws {
        let harness = try Harness()
        defer { harness.restore() }
        let session = try harness.open()
        let probe = RegistryProbe()
        let factory = try harness.claim(session)
        _ = probe.registry.attach(harness.occurrence, factory: factory, context: harness.fixture.context(), hostWidth: 320)

        var send = try #require(Fixtures.request("send-accepted.json") as? [String: Any])
        send["handle"] = try #require(session.records().first?.handle)
        send["epoch"] = session.epoch
        let surrender: [String: Any] = ["view_id": "v1", "epoch": session.epoch, "handle": send["handle"] ?? ""]
        func message(_ probe: String) -> [String: Any] {
            var copy = send
            copy["payload"] = ["probe": probe]
            return copy
        }

        let replies = try [
            harness.call(SlotWire.methodSend, message("P1")),
            harness.call(SlotWire.methodSend, message("P2")),
            harness.call(SlotWire.methodSurrender, surrender),
            harness.call(SlotWire.methodSend, message("P3")),
        ].map { ($0 as? [String: Any])?["success"] as? Bool }

        #expect(harness.fixture.receipts == ["P1", "P2"])
        #expect(replies == [true, true, true, false])
    }

    @Test("the ordinary entry point does not know the custom element methods")
    func ordinaryExecuteDoesNotKnowTheMethods() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let session = try harness.open()
        let attachment = FakeAttachment()
        _ = try harness.attach(session, attachment)

        for name in ["subscribe-no-host.json", "unsubscribe.json", "send-accepted.json", "surrender.json"] {
            let data = await AdaptyPlugin.execute(withJson: try Fixtures.body(name))
            let response = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(response["success"] == nil && response["error"] != nil, "\(name)")
        }
        #expect(attachment.sent.isEmpty && attachment.surrenderCount == 0)
        #expect(harness.sessions.subscriptionCount == 0)
    }

    @Test("the ordered entry answers a malformed request with the decoding error and ignores other methods")
    func orderedEntryMalformedAndUnknown() throws {
        let harness = try Harness()
        defer { harness.restore() }
        let session = try harness.open()
        let attachment = FakeAttachment()
        _ = try harness.attach(session, attachment)

        let send = try #require(Fixtures.request("send-accepted.json") as? [String: Any])
        let surrender = try #require(Fixtures.request("surrender.json") as? [String: Any])
        func edited(_ base: [String: Any], _ change: (inout [String: Any]) -> Void) -> [String: Any] {
            var copy = base
            change(&copy)
            return copy
        }
        let cases: [(String, String, Any)] = [
            ("subscribe without view_id", SlotWire.methodSubscribe, ["subscription_id": "s1"]),
            ("subscribe with a numeric view_id", SlotWire.methodSubscribe, ["view_id": 1, "subscription_id": "s1"]),
            ("subscribe under another method", SlotWire.methodSubscribe, ["method": SlotWire.methodUnsubscribe, "view_id": "v1", "subscription_id": "s1"]),
            ("unsubscribe without subscription_id", SlotWire.methodUnsubscribe, [String: Any]()),
            ("send without payload", SlotWire.methodSend, edited(send) { $0["payload"] = nil }),
            ("send with an array payload", SlotWire.methodSend, edited(send) { $0["payload"] = [1] }),
            ("send with a bad handle", SlotWire.methodSend, edited(send) { $0["handle"] = "h 1" }),
            ("send with a negative epoch", SlotWire.methodSend, edited(send) { $0["epoch"] = -1 }),
            ("send with a fractional epoch", SlotWire.methodSend, edited(send) { $0["epoch"] = 1.5 }),
            ("send with an epoch above 2^53-1", SlotWire.methodSend, edited(send) { $0["epoch"] = 9_007_199_254_740_992 as Int64 }),
            ("surrender without epoch", SlotWire.methodSurrender, edited(surrender) { $0["epoch"] = nil }),
            ("surrender with an empty handle", SlotWire.methodSurrender, edited(surrender) { $0["handle"] = "" }),
        ]
        for (label, method, args) in cases {
            let response = try #require(try harness.call(method, args) as? [String: Any], "\(label)")
            #expect(response["success"] == nil, "\(label)")
            let error = try #require(response["error"] as? [String: Any], "\(label)")
            #expect(error["adapty_code"] as? Int == 2006, "\(label)")
        }
        let notJSON = try #require(AdaptyPlugin.executeCustomElementRequest(method: SlotWire.methodSend, withJson: Data("not json".utf8)))
        let failure = try #require(try JSONSerialization.jsonObject(with: notJSON) as? [String: Any])
        #expect((failure["error"] as? [String: Any])?["adapty_code"] as? Int == 2006)

        #expect(AdaptyPlugin.executeCustomElementRequest(method: "get_paywall", withJson: Data("{}".utf8)) == nil)
        #expect(attachment.sent.isEmpty && attachment.surrenderCount == 0)
        #expect(harness.sessions.subscriptionCount == 0)
    }

    // MARK: - Event

    @Test("the change event carries the fixture shape through the plugin event encoder")
    func eventCarriesTheFixtureShape() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        _ = try harness.callFixture("subscribe-no-host.json")

        let session = try harness.open()
        harness.frames.tick()
        try harness.fixture.setRating(4)
        let renderer = try harness.attach(session, FakeAttachment())
        harness.frames.tick()
        renderer.offer(Harness.offer(token: 7))
        harness.frames.tick()

        let events = harness.handler.events
        #expect(events.map(\.id) == Array(repeating: SlotWire.eventChanged, count: 3))
        #expect(events.compactMap { (($0.json as? [String: Any])?["snapshot"] as? [String: Any])?["version"] as? Int } == [1, 2, 3])
        let last = try #require(events.last)
        expectJSONEqual(try Fixtures.object("event-first-offer.json"), last.json, "event")
    }

    @Test("change events bypass the 32-entry pending queue of flow view events")
    func eventsDoNotEnterPluginPendingQueue() async throws {
        // RN iOS: a flow view's own handler feeds the 32-entry pending queue while JS does not
        // listen; the shared plugin handler does not queue.
        let wrapper = PendingQueueModel(limit: 32)
        let harness = try Harness(eventHandler: wrapper.shared)
        defer { harness.restore() }

        wrapper.flowView.handle(event: StubEvent(id: "flow_view_did_appear"))
        _ = try harness.callFixture("subscribe-no-host.json")
        let session = try harness.open()
        harness.frames.tick()
        let renderer = try harness.attach(session, FakeAttachment())
        harness.frames.tick()
        for token in 1 ... 40 {
            renderer.offer(Harness.offer(token: Int64(token)))
            harness.frames.tick()
        }

        #expect(wrapper.queue == ["flow_view_did_appear"])
        #expect(wrapper.sharedIds.count == 42)
        #expect(wrapper.sharedIds.allSatisfy { $0 == SlotWire.eventChanged })
    }

    // MARK: - Façade

    @Test("the façade serves the runtime's sessions; closeRuntime through it releases everything")
    func facadeServesTheRuntimeSessions() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        #expect(AdaptyPlugin.customElementSessions as AnyObject === harness.sessions)

        _ = try harness.callFixture("subscribe-no-host.json")
        let session = try harness.open()
        let attachment = FakeAttachment()
        _ = try harness.attach(session, attachment)

        AdaptyPlugin.customElementSessions.closeRuntime()
        #expect(harness.sessions.subscriptionCount == 0 && harness.sessions.routeCount == 0)
        #expect(attachment.surrenderCount == 1)
        let (send, _) = try harness.callFixture("send-rejected.json")
        expectJSONEqual(try Fixtures.response("send-rejected.json"), send, "send after closeRuntime")
    }

    // MARK: - Setup owner

    @Test("an ordinary setup opens no session, passes no resolver and emits nothing")
    func setupWithoutTypesOpensNoSession() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let setup = AdaptyPluginFlowSetup(sessions: harness.sessions)

        let ticket = setup.begin(viewId: "v1", types: [])
        #expect(setup.session == nil && setup.customElementsResolver == nil)
        let resolvers = Box<[Bool]>([])
        let configuration = try await setup.load(
            ticket: ticket,
            isHostCurrent: { true },
            load: { resolver in
                resolvers.value.append(resolver == nil)
                return FakeConfiguration()
            },
            release: { $0.released += 1 }
        )
        #expect(configuration != nil && resolvers.value == [true])

        setup.end()
        #expect(harness.sessions.routeCount == 0 && harness.sessions.subscriptionCount == 0)
        #expect(harness.frames.posted == 0 && harness.handler.events.isEmpty)
        #expect(harness.epochs.last == 0)
        #expect(configuration?.released == 0)
    }

    @Test("a setup completion registers only for the current host and setup generation")
    func setupCompletionRegistersOnlyForTheCurrentHost() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let setup = AdaptyPluginFlowSetup(sessions: harness.sessions)

        // Re-setup while loading: the first completion registers nothing, its session is closed.
        let first = setup.begin(viewId: "v1", types: ["review_card"])
        let firstSession = try #require(setup.session)
        let passed = Box<[AnyObject?]>([])
        let stale = try await setup.load(ticket: first, isHostCurrent: { true }, load: { resolver in
            passed.value.append(resolver as AnyObject?)
            _ = setup.begin(viewId: "v1", types: ["review_card"])
            return FakeConfiguration()
        }, release: { $0.released += 1 })
        #expect(stale == nil)
        #expect(passed.value.first.flatMap { $0 } === firstSession.resolver as AnyObject)
        #expect(!firstSession.isOpen && !setup.isCurrent(first))

        // The host dropped or reconfigured itself while loading.
        let second = setup.begin(viewId: "v1", types: ["review_card"])
        let dropped = try await setup.load(ticket: second, isHostCurrent: { false }, load: { _ in FakeConfiguration() }, release: { $0.released += 1 })
        #expect(dropped == nil)

        // A newer host fenced this session under the same view id.
        let third = setup.begin(viewId: "v1", types: ["review_card"])
        let other = AdaptyPluginFlowSetup(sessions: harness.sessions)
        let fenced = try await setup.load(ticket: third, isHostCurrent: { true }, load: { _ in
            _ = other.begin(viewId: "v1", types: ["review_card"])
            return FakeConfiguration()
        }, release: { $0.released += 1 })
        #expect(fenced == nil && !setup.isCurrent(third))

        // Current: registered and kept until the setup ends.
        let fourth = setup.begin(viewId: "v1", types: ["review_card"])
        let session = try #require(setup.session)
        let configuration = try #require(try await setup.load(ticket: fourth, isHostCurrent: { true }, load: { _ in FakeConfiguration() }, release: { $0.released += 1 }))
        #expect(setup.isCurrent(fourth) && session.isOpen && configuration.released == 0)
        setup.end()
        #expect(configuration.released == 1 && !session.isOpen && !setup.isCurrent(fourth))
        setup.end()
        #expect(configuration.released == 1)

        // A stale ticket cannot load at all.
        let late = try await setup.load(ticket: fourth, isHostCurrent: { true }, load: { _ in
            Issue.record("a stale ticket loaded")
            return FakeConfiguration()
        }, release: { $0.released += 1 })
        #expect(late == nil)
        other.end()
    }

    @Test("ending a setup closes its session and releases the flow's kept hosted elements")
    func setupEndReleasesTheKeptHostedElements() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let setup = AdaptyPluginFlowSetup(sessions: harness.sessions)
        try harness.fixture.setRating(4)
        let occurrence = harness.occurrence

        weak var weakSession: HostedElementSession?
        weak var composite: AnyObject?
        let model: AdaptyUICustomElementsViewModel
        let attachment: HostedSlotAttachment
        do {
            let ticket = setup.begin(viewId: "v1", types: ["review_card"])
            let session = try #require(setup.session as? HostedElementSession)
            model = try #require(try await setup.load(
                ticket: ticket,
                isHostCurrent: { true },
                load: { AdaptyUICustomElementsViewModel(customElementsResolver: $0) },
                release: { $0.releaseHostedElements() }
            ))
            #expect(model.customElementsResolver as AnyObject === session.resolver as AnyObject)
            guard case let .hosted(factory) = model.resolveCustomElement(type: "review_card", id: "r", context: harness.fixture.context()) else {
                Issue.record("the declared type is not claimed")
                return
            }
            attachment = model.hostedElements.attach(occurrence, factory: factory, context: harness.fixture.context(), hostWidth: 320)
            harness.frames.tick()
            #expect(session.records().count == 1)
            weakSession = session
            composite = session.resolver as AnyObject
        }

        setup.end()
        #expect(attachment.isRetired && attachment.isDisposed && !model.hostedElements.isSurrendered(occurrence))
        #expect(model.hostedElements.peek(occurrence) == nil)
        harness.frames.tick()
        #expect(weakSession == nil)
        // The registry's view model keeps the resolver after the session is gone.
        #expect(composite != nil)

        // A new setup of the host gets its own composite and registry.
        let next = setup.begin(viewId: "v1", types: ["review_card"])
        let nextModel = try #require(try await setup.load(
            ticket: next,
            isHostCurrent: { true },
            load: { AdaptyUICustomElementsViewModel(customElementsResolver: $0) },
            release: { $0.releaseHostedElements() }
        ))
        guard case .hosted = nextModel.resolveCustomElement(type: "review_card", id: "r", context: harness.fixture.context()) else {
            Issue.record("the declared type is not claimed")
            return
        }
        #expect(nextModel.customElementsResolver as AnyObject !== composite)
        #expect(nextModel.hostedElements !== model.hostedElements)
        setup.end()
    }

    // MARK: - Late paths on a real UIBuilder registry

    @Test("a late attach to a closed or fenced session is inert on a real registry attachment")
    func lateAttachToAnEndedSessionIsInert() async throws {
        for fence in [false, true] {
            let harness = try Harness()
            defer { harness.restore() }
            _ = try harness.callFixture("subscribe-no-host.json")
            let probe = RegistryProbe()
            let session = try harness.open()
            let factory = try harness.claim(session)

            let replacement: HostedElementSession? = fence ? try harness.open() : nil
            if !fence { session.close() }
            harness.frames.tick()
            let eventsBefore = harness.handler.events.count

            // UIBuilder runs a factory it got before the session ended; the session ends the attachment inside `attached`.
            let attachment = probe.registry.attach(harness.occurrence, factory: factory, context: harness.fixture.context(), hostWidth: 320)
            #expect(attachment.isRetired && !probe.registry.isSurrendered(harness.occurrence), "fence \(fence)")
            #expect(attachment.beginBinding(child: UIView()) == nil)
            #expect(!attachment.send(["n": 1]))
            #expect(!attachment.isReady)
            try await settle()
            #expect(probe.latched.value == 0 && probe.dispatched.value == 0)
            #expect(session.records().isEmpty && replacement?.records().isEmpty != false)
            harness.frames.tick()
            #expect(harness.handler.events.count == eventsBefore)
            if let replacement {
                #expect(harness.handler.lastSnapshot?["epoch"] as? Int == Int(replacement.epoch))
            }
        }
    }

    @Test("a late attach after runtime loss falls back exactly once on a real registry attachment")
    func lateAttachAfterRuntimeLossFallsBackOnce() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let probe = RegistryProbe()
        let session = try harness.open()
        let factory = try harness.claim(session)

        harness.sessions.closeRuntime()
        let attachment = probe.registry.attach(harness.occurrence, factory: factory, context: harness.fixture.context(), hostWidth: 320)
        #expect(attachment.isRetired && probe.registry.isSurrendered(harness.occurrence))

        try await settle()
        #expect(probe.latched.value == 1)
        #expect(attachment.isDisposed && probe.registry.peek(harness.occurrence) == nil)
        #expect(probe.dispatched.value == 0)
    }

    @Test("a send before a later fence in the same turn is dispatched; after the fence it is rejected")
    func sendThenFenceInTheSameTurn() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let probe = RegistryProbe()
        let session = try harness.open()
        let factory = try harness.claim(session)
        _ = probe.registry.attach(harness.occurrence, factory: factory, context: harness.fixture.context(), hostWidth: 320)
        let key = SlotKey(epoch: session.epoch, handle: try #require(session.records().first?.handle))

        #expect(session.send(key, payload: ["n": 1]))
        #expect(probe.dispatched.value == 1)
        _ = try harness.open()
        #expect(!session.send(key, payload: ["n": 2]))
        #expect(probe.dispatched.value == 1)
    }
}

// MARK: - Harness

@MainActor
private final class Box<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

@MainActor
private final class EpochCounter {
    var last: Int64 = 0
    func next() -> Int64 {
        last += 1
        return last
    }
}

@MainActor
private final class FakeFrames: PluginFrameScheduler {
    private(set) var posted = 0
    private var pending: [(id: Int, block: @MainActor () -> Void)] = []

    func postFrame(_ block: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        posted += 1
        let id = posted
        pending.append((id, block))
        return { [weak self] in self?.pending.removeAll { $0.id == id } }
    }

    func tick() {
        let batch = pending
        pending = []
        batch.forEach { $0.block() }
    }
}

/// Records plugin events as their encoded JSON, the way a wrapper serializes them.
private final class RecordingHandler: EventHandler, @unchecked Sendable {
    struct Recorded {
        let id: String
        let json: Any
    }

    private let lock = NSLock()
    private var recorded: [Recorded] = []

    var events: [Recorded] { lock.locked { recorded } }
    var lastSnapshot: [String: Any]? { (events.last?.json as? [String: Any])?["snapshot"] as? [String: Any] }

    func handle(event: AdaptyPluginEvent) {
        let json = (try? event.asAdaptyJsonData).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? NSNull()
        lock.locked { recorded.append(Recorded(id: event.id, json: json)) }
    }
}

private extension NSLock {
    func locked<T>(_ body: () -> T) -> T {
        lock()
        defer { unlock() }
        return body()
    }
}

private struct StubEvent: AdaptyPluginEvent {
    let id: String
}

/// RN iOS event paths: a flow view's handler queues up to `limit` events while JS does not listen
/// (oldest dropped); the shared plugin handler never queues.
private final class PendingQueueModel: @unchecked Sendable {
    private final class Handler: EventHandler, @unchecked Sendable {
        let body: (AdaptyPluginEvent) -> Void
        init(_ body: @escaping (AdaptyPluginEvent) -> Void) { self.body = body }
        func handle(event: AdaptyPluginEvent) { body(event) }
    }

    private let limit: Int
    private let lock = NSLock()
    private var pending: [String] = []
    private var passed: [String] = []

    init(limit: Int) {
        self.limit = limit
    }

    var queue: [String] { lock.locked { pending } }
    var sharedIds: [String] { lock.locked { passed } }

    var flowView: any EventHandler {
        Handler { [self] event in
            lock.locked {
                if pending.count >= limit { pending.removeFirst() }
                pending.append(event.id)
            }
        }
    }

    var shared: any EventHandler {
        Handler { [self] event in lock.locked { passed.append(event.id) } }
    }
}

@MainActor
private final class FakeBinding: AdaptySlotBinding {
    let mountPoint = UIView()
    func didMount() {}
    func submitMeasuredSize(_: CGSize, forOffer _: Int64) {}
    func releaseBinding() {}
}

@MainActor
private final class FakeAttachment: AdaptySlotAttachment {
    var accepts = true
    private(set) var sent: [[String: any Sendable]] = []
    private(set) var surrenderCount = 0
    private(set) var retireCount = 0

    private var isEnded: Bool { retireCount > 0 || surrenderCount > 0 }

    func beginBinding(child _: UIView) -> (any AdaptySlotBinding)? {
        isEnded ? nil : FakeBinding()
    }

    func send(_ payload: [String: any Sendable]) -> Bool {
        guard !isEnded, accepts else { return false }
        sent.append(payload)
        return true
    }

    func surrender() {
        surrenderCount += 1
    }

    func retire() {
        retireCount += 1
    }
}

@MainActor
private final class FakeConfiguration {
    var released = 0
}

/// A bare UIBuilder registry that counts script hand-offs.
@MainActor
private final class RegistryProbe {
    let registry = AdaptyUIHostedElementRegistry()
    let dispatched = Box(0)
    let latched = Box(0)

    init() {
        let dispatched = dispatched
        let latched = latched
        registry.dispatch = { context, payload in
            dispatched.value += 1
            return context.dispatchMessage(payload)
        }
        registry.onSurrenderLatched = { latched.value += 1 }
    }
}

@MainActor
private final class Harness {
    let frames: FakeFrames
    let epochs: EpochCounter
    let handler: RecordingHandler
    let sessions: HostedElementSessions
    let router: CustomElementRouter
    let fixture: RoutingContextFixture
    private let previous: CustomElementRouter

    init(eventHandler: (any EventHandler)? = nil) throws {
        let frames = FakeFrames()
        let epochs = EpochCounter()
        let handler = RecordingHandler()
        self.frames = frames
        self.epochs = epochs
        self.handler = handler
        sessions = HostedElementSessions(scheduler: frames, nextEpoch: { epochs.next() })
        router = CustomElementRouter(sessions: sessions, eventHandler: eventHandler ?? handler)
        fixture = try RoutingContextFixture()
        previous = CustomElementRouter.current
        CustomElementRouter.current = router
    }

    func restore() {
        CustomElementRouter.current = previous
    }

    var occurrence: HostedElementOccurrence {
        HostedElementOccurrence(screenInstanceId: fixture.screen.id, customType: "review_card", customId: "r")
    }

    static func offer(token: Int64) -> AdaptySlotOffer {
        AdaptySlotOffer(token: token, maxWidthPoints: 240, direction: .leftToRight)
    }

    /// The ordered entry the way RN calls it: the method apart from the arguments.
    func call(_ method: String, _ args: Any) throws -> Any {
        let data = try JSONSerialization.data(withJSONObject: args)
        let reply = try #require(AdaptyPlugin.executeCustomElementRequest(method: method, withJson: data))
        return try JSONSerialization.jsonObject(with: reply)
    }

    /// A fixture's request, method included, through the ordered entry.
    func callFixture(_ name: String) throws -> (Any, String) {
        let method = try #require((Fixtures.request(name) as? [String: Any])?["method"] as? String)
        let reply = try #require(AdaptyPlugin.executeCustomElementRequest(method: method, withJson: try Fixtures.body(name)))
        return (try JSONSerialization.jsonObject(with: reply), String(decoding: reply, as: UTF8.self))
    }

    func open(_ viewId: String = "v1", types: Set<String> = ["review_card"]) throws -> HostedElementSession {
        try #require(sessions.open(viewId: viewId, types: types) as? HostedElementSession)
    }

    /// Attaches through the session's real lookup → factory → renderer path.
    func attach(_ session: HostedElementSession, _ attachment: FakeAttachment) throws -> PluginSlotRenderer {
        let factory = try #require(session.lookup("review_card", "r"))
        let renderer = try #require(factory() as? PluginSlotRenderer)
        renderer.attached(attachment, context: fixture.context())
        return renderer
    }

    /// The resolver's real hosted claim.
    func claim(_ session: HostedElementSession) throws -> AdaptyHostedFactory {
        let hosted = try #require(session.resolver as? AdaptyUIHostedElements)
        guard case let .hosted(factory) = hosted.resolution(type: "review_card", id: "r", context: fixture.context()) else {
            throw ClaimError()
        }
        return factory
    }
}

private struct ClaimError: Error {}

/// A few main-queue turns: posted ends and re-render requests run.
@MainActor
private func settle() async throws {
    for _ in 0 ..< 5 {
        try await Task.sleep(nanoseconds: 10_000_000)
    }
}

/// Waits (up to about 2 s) for `condition`; the main actor runs other jobs meanwhile.
@MainActor
private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
    for _ in 0 ..< 400 where !condition() {
        try await Task.sleep(nanoseconds: 5_000_000)
    }
}

/// `review_card`/`r` of `event-first-offer.json`: a payload, a set and an unset binding, a string and a color.
@MainActor
private struct RoutingContextFixture {
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let element: VC.CustomElement
    let screen: VS.ScreenInstance

    private static let script = """
    function handleSDKEvent(event) { if (event.name === 'customElementMsg') { \
    globalThis.receipts = (globalThis.receipts || []).concat([event.payload.probe]); } }
    """

    /// The `probe` of every custom element message the flow script received, in order.
    var receipts: [String] {
        let path = "(globalThis.receipts || [])"
        let value = configuration.stateViewModel.stateHolder.current.debug(path: path)
        guard value.hasPrefix(path + ": "),
              let data = value.dropFirst(path.count + 2).data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [String]
        else { return ["<unreadable: \(value)>"] }
        return list
    }

    private static let rating = VC.Variable(path: ["rating"], setter: nil, scope: .global, converter: nil)
    private static let comment = VC.Variable(path: ["comment"], setter: nil, scope: .global, converter: nil)

    init() throws {
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "screens": {
                "main": {
                  "content": { "type": "custom", "custom_id": "r", "custom_type": "review_card" }
                }
              },
              "localizations": [{ "id": "en", "strings": [{ "id": "title", "value": ["Reviews"] }] }],
              "scripts": [{ "type": "js", "content": "\(Self.script)" }]
            }
            """,
            configuration: .init(device: .phone)
        )
        let viewConfiguration = try schema.extractUIConfiguration(
            id: "custom-element-routing-test",
            withLocaleId: "en",
            envoriment: .customElementRoutingTest
        )
        configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "custom-element-routing-test",
            viewConfiguration: viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil
        )
        element = VC.CustomElement(
            id: "r",
            type: "review_card",
            assets: ["accent": .color(VC.Color(customId: nil, data: 0x3344_55FF))],
            strings: ["title": .stringId("title", nil)],
            bindings: ["rating": Self.rating, "comment": Self.comment],
            payload: #"{"variant":"compact"}"#,
            fallback: nil
        )
        let mainScreen = try #require(viewConfiguration.screens["main"])
        screen = VS.ScreenInstance(
            id: "screen-instance",
            navigatorId: "root",
            configuration: mainScreen,
            contextPath: ["Screens", "main"]
        )
    }

    func setRating(_ value: Double) throws {
        try configuration.stateViewModel.stateHolder.current.setValue(
            variable: Self.rating,
            value: value,
            screenInstance: screen
        )
    }

    func context(isEnabled: Bool = true) -> AdaptyUICustomElementContext {
        AdaptyUICustomElementContext(
            element: element,
            screen: screen,
            colorScheme: .light,
            showsDebugPlaceholders: false,
            isEnabled: isEnabled,
            stateRevision: configuration.stateViewModel.stateRevision,
            assetsViewModel: configuration.assetsViewModel,
            stateViewModel: configuration.stateViewModel,
            productsViewModel: configuration.productsViewModel,
            tagResolverViewModel: configuration.tagResolverViewModel
        )
    }
}

private extension VC.EnvironmentConstants {
    static let customElementRoutingTest = Self(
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

// MARK: - Fixtures and JSON

private enum Fixtures {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/custom-elements-v1", isDirectory: true)

    static func object(_ name: String) throws -> [String: Any] {
        let data = try Data(contentsOf: directory.appendingPathComponent(name))
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    static func request(_ name: String) throws -> Any {
        try #require(object(name)["request"])
    }

    static func response(_ name: String) throws -> Any {
        try #require(object(name)["response"])
    }

    /// The request as a request body (method included).
    static func body(_ name: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: request(name))
    }
}

private func expectJSONEqual(_ expected: Any, _ actual: Any, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(jsonEqual(expected, actual), "\(label)\nexpected: \(expected)\nactual: \(actual)", sourceLocation: sourceLocation)
}

private func isBool(_ number: NSNumber) -> Bool {
    CFGetTypeID(number) == CFBooleanGetTypeID()
}

/// JSON equality with numeric comparison of numbers.
private func jsonEqual(_ lhs: Any, _ rhs: Any) -> Bool {
    switch (lhs, rhs) {
    case (is NSNull, is NSNull):
        return true
    case let (l as NSNumber, r as NSNumber):
        return isBool(l) == isBool(r) && l.compare(r) == .orderedSame
    case let (l as String, r as String):
        return l == r
    case let (l as [Any], r as [Any]):
        return l.count == r.count && zip(l, r).allSatisfy(jsonEqual)
    case let (l as [String: Any], r as [String: Any]):
        return Set(l.keys) == Set(r.keys) && l.allSatisfy { key, value in r[key].map { jsonEqual(value, $0) } ?? false }
    default:
        return false
    }
}

#endif
