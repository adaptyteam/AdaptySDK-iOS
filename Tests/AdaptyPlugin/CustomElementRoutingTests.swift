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

/// Custom element requests through the real plugin entry point, the change event, the setup owner
/// and the late paths of a real UIBuilder registry. Swaps the process router, hence serialized.
@Suite("Plugin custom element routing", .serialized)
@MainActor
struct CustomElementRoutingTests {
    // MARK: - Requests

    @Test("subscribe routes and returns the fixture shape, epoch written as null")
    func subscribeRoutesAndReturnsTheFixtureShape() async throws {
        let harness = try Harness()
        defer { harness.restore() }

        let (response, raw) = try await harness.callFixture("subscribe-no-host.json")
        expectJSONEqual(try Fixtures.response("subscribe-no-host.json"), response, "subscribe reply")
        #expect(raw.contains(#""epoch":null"#))
        #expect(harness.sessions.subscriptionCount == 1)

        // RN passes the method next to arguments without it.
        let again = try await harness.call(SlotWire.methodSubscribe, ["view_id": "v1", "subscription_id": "s1"])
        expectJSONEqual(try Fixtures.response("subscribe-no-host.json"), again, "re-subscribe reply")
        #expect(harness.sessions.subscriptionCount == 1)
        #expect(harness.frames.posted == 0)

        // With a host, the reply carries the newest set, an unpublished change included.
        let session = try harness.open()
        _ = try harness.attach(session, FakeAttachment())
        let newest = try #require(try await harness.call(SlotWire.methodSubscribe, ["view_id": "v1", "subscription_id": "s2"]) as? [String: Any])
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

        _ = try await harness.callFixture("subscribe-no-host.json")
        let session = try harness.open()
        harness.frames.tick()
        #expect(harness.handler.events.count == 1)

        let (response, _) = try await harness.callFixture("unsubscribe.json")
        expectJSONEqual(try Fixtures.response("unsubscribe.json"), response, "unsubscribe reply")
        #expect(harness.sessions.subscriptionCount == 0)
        let (repeated, _) = try await harness.callFixture("unsubscribe.json")
        expectJSONEqual(try Fixtures.response("unsubscribe.json"), repeated, "repeated unsubscribe reply")

        // No event after unsubscribe.
        _ = try harness.attach(session, FakeAttachment())
        harness.frames.tick()
        #expect(harness.handler.events.count == 1)
    }

    @Test("send routes to the attachment and replies with its settlement in the fixture shape")
    func sendRoutesAndReturnsTheFixtureShape() async throws {
        let cases: [(String, AdaptySlotSendResult)] = [
            ("send-accepted.json", .accepted),
            ("send-disabled.json", .disabled),
            ("send-timed-out.json", .timedOut),
            ("send-queue-full.json", .queueFull),
            ("send-detached.json", .detached),
        ]
        for (name, result) in cases {
            let harness = try Harness()
            defer { harness.restore() }
            let session = try harness.open()
            #expect(session.epoch == 1)
            let attachment = FakeAttachment()
            attachment.result = result
            let renderer = try harness.attach(session, attachment)
            #expect(renderer.handle == "h1")

            let (response, _) = try await harness.callFixture(name)
            expectJSONEqual(try Fixtures.response(name), response, name)

            // The payload reaches the attachment as plain JSON, the null kept.
            let payload = try #require(attachment.sent.first)
            #expect(attachment.sent.count == 1)
            #expect(HostedSendPayload.isSendable(payload))
            #expect(payload["action"] as? String == "like")
            #expect(payload["count"] as? Int == 1)
            let meta = try #require(payload["meta"] as? [String: any Sendable])
            #expect(meta["source"] is NSNull)
        }
    }

    @Test("a send without a current session or with a stale key is detached at once")
    func sendWithoutSessionOrStaleKeyIsDetached() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let detached = try Fixtures.response("send-detached.json")

        // No host for the view yet.
        let (noHost, _) = try await harness.callFixture("send-accepted.json")
        expectJSONEqual(detached, noHost, "no host")
        #expect(harness.sessions.routeCount == 0)

        let a = try harness.open()
        let attachment = FakeAttachment()
        _ = try harness.attach(a, attachment)

        // Another epoch, another handle.
        var request = try #require(Fixtures.request("send-accepted.json") as? [String: Any])
        request["epoch"] = 2
        expectJSONEqual(detached, try await harness.call(SlotWire.methodSend, request), "stale epoch")
        request["epoch"] = 1
        request["handle"] = "h2"
        expectJSONEqual(detached, try await harness.call(SlotWire.methodSend, request), "unknown handle")

        // A closed host.
        a.close()
        let (closed, _) = try await harness.callFixture("send-accepted.json")
        expectJSONEqual(detached, closed, "closed host")
        #expect(attachment.sent.isEmpty)
    }

    @Test("the send reply waits for the attachment's single settlement")
    func sendReplyWaitsForTheSettlement() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let session = try harness.open()
        let attachment = FakeAttachment()
        attachment.holds = true
        _ = try harness.attach(session, attachment)

        let request = try Fixtures.body("send-accepted.json")
        let reply = Box<Data?>(nil)
        let task = Task { @MainActor in reply.value = await AdaptyPlugin.execute(withJson: request) }
        try await waitUntil { attachment.heldCount > 0 }
        #expect(attachment.heldCount == 1)
        try await settle()
        #expect(reply.value == nil)

        attachment.releaseHeld()
        await task.value
        let response = try JSONSerialization.jsonObject(with: try #require(reply.value))
        expectJSONEqual(try Fixtures.response("send-accepted.json"), response, "settled reply")
    }

    @Test("the ordered entry reaches the attachment FIFO synchronously, in call order, surrender after send included")
    func orderedEntryPreservesCallOrder() throws {
        let harness = try Harness()
        defer { harness.restore() }
        let session = try harness.open()
        let attachment = FakeAttachment()
        attachment.holds = true
        _ = try harness.attach(session, attachment)

        var big = try #require(Fixtures.request("send-accepted.json") as? [String: Any])
        var small = big
        big["payload"] = ["n": 1, "pad": String(repeating: "x", count: 200_000)]
        small["payload"] = ["n": 2]
        var surrender = try #require(Fixtures.request("surrender-applied.json") as? [String: Any])
        surrender["handle"] = big["handle"]
        surrender["epoch"] = big["epoch"]

        let replies = Box<[Data]>([])
        let enqueue = { (method: String, args: [String: Any]) throws in
            let data = try JSONSerialization.data(withJSONObject: args)
            let known = AdaptyPlugin.executeCustomElementRequest(method: method, withJson: data) { replies.value.append($0) }
            #expect(known)
        }
        try enqueue(SlotWire.methodSend, big)
        try enqueue(SlotWire.methodSend, small)
        // No hop between the call and the enqueue.
        #expect(attachment.sent.compactMap { $0["n"] as? Int } == [1, 2])
        try enqueue(SlotWire.methodSurrender, surrender)
        #expect(attachment.surrenders.count == 1)
        #expect(attachment.sent.count == 2)
        #expect(replies.value.count == 1) // the surrender reply; the sends wait for settlement
        attachment.releaseHeld()
        #expect(replies.value.count == 3)
    }

    @Test("the ordered entry answers a malformed request through the failure branch and ignores other methods")
    func orderedEntryMalformedAndUnknown() throws {
        let harness = try Harness()
        defer { harness.restore() }
        let replies = Box<[Data]>([])
        let handled = AdaptyPlugin.executeCustomElementRequest(method: SlotWire.methodSend, withJson: Data("{}".utf8)) { replies.value.append($0) }
        #expect(handled)
        let first = try #require(replies.value.first)
        let failure = try #require(JSONSerialization.jsonObject(with: first) as? [String: Any])
        #expect(failure["error"] != nil)
        let other = AdaptyPlugin.executeCustomElementRequest(method: "get_paywall", withJson: Data("{}".utf8)) { replies.value.append($0) }
        #expect(!other)
        #expect(replies.value.count == 1)
    }

    @Test("surrender routes and returns the fixture shape; a repeat is not applied")
    func surrenderRoutesAndReturnsTheFixtureShape() async throws {
        let harness = try Harness()
        defer { harness.restore() }

        let (noHost, _) = try await harness.callFixture("surrender-applied.json")
        expectJSONEqual(try Fixtures.response("surrender-repeat.json"), noHost, "no host")

        let session = try harness.open()
        let attachment = FakeAttachment()
        _ = try harness.attach(session, attachment)

        let (applied, _) = try await harness.callFixture("surrender-applied.json")
        expectJSONEqual(try Fixtures.response("surrender-applied.json"), applied, "first surrender")
        #expect(attachment.surrenders == [.rendererFailed])
        #expect(session.records().isEmpty)

        let (repeated, _) = try await harness.callFixture("surrender-repeat.json")
        expectJSONEqual(try Fixtures.response("surrender-repeat.json"), repeated, "repeated surrender")
        #expect(attachment.surrenders == [.rendererFailed])
    }

    @Test("malformed requests answer through the decoding-failed error branch, never a success")
    func malformedRequestsUseTheErrorBranch() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let session = try harness.open()
        let attachment = FakeAttachment()
        _ = try harness.attach(session, attachment)

        let send = try #require(Fixtures.request("send-accepted.json") as? [String: Any])
        let surrender = try #require(Fixtures.request("surrender-applied.json") as? [String: Any])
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
            ("surrender with an unknown reason", SlotWire.methodSurrender, edited(surrender) { $0["reason"] = "boom" }),
            ("surrender without reason", SlotWire.methodSurrender, edited(surrender) { $0["reason"] = nil }),
            ("surrender with an empty handle", SlotWire.methodSurrender, edited(surrender) { $0["handle"] = "" }),
        ]
        for (label, method, args) in cases {
            let response = try #require(try await harness.call(method, args) as? [String: Any], "\(label)")
            #expect(response["success"] == nil, "\(label)")
            let error = try #require(response["error"] as? [String: Any], "\(label)")
            #expect(error["adapty_code"] as? Int == 2006, "\(label)")
        }
        let notJSON = try JSONSerialization.jsonObject(with: await AdaptyPlugin.execute(method: SlotWire.methodSend, withJson: Data("not json".utf8)))
        #expect((notJSON as? [String: Any])?["success"] == nil)
        #expect(((notJSON as? [String: Any])?["error"] as? [String: Any])?["adapty_code"] as? Int == 2006)

        #expect(attachment.sent.isEmpty && attachment.surrenders.isEmpty)
        #expect(harness.sessions.subscriptionCount == 0)
    }

    // MARK: - Event

    @Test("the change event carries the fixture shape through the plugin event encoder")
    func eventCarriesTheFixtureShape() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        _ = try await harness.callFixture("subscribe-no-host.json")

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
        _ = try await harness.callFixture("subscribe-no-host.json")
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

        _ = try await harness.callFixture("subscribe-no-host.json")
        let session = try harness.open()
        let attachment = FakeAttachment()
        _ = try harness.attach(session, attachment)

        AdaptyPlugin.customElementSessions.closeRuntime()
        #expect(harness.sessions.subscriptionCount == 0 && harness.sessions.routeCount == 0)
        #expect(attachment.surrenders == [.rendererUnavailable])
        let (send, _) = try await harness.callFixture("send-accepted.json")
        expectJSONEqual(try Fixtures.response("send-detached.json"), send, "send after closeRuntime")
    }

    // MARK: - Setup owner

    @Test("an ordinary setup opens no session, passes no resolver and emits nothing")
    func setupWithoutTypesOpensNoSession() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let setup = AdaptyPluginFlowSetup(sessions: harness.sessions)

        let ticket = setup.begin(viewId: "v1", types: [], protocol: 1)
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

        // A host declaring types without a supported protocol is ordinary too.
        for version in [nil, 2] as [Int?] {
            _ = setup.begin(viewId: "v1", types: ["review_card"], protocol: version)
            #expect(setup.session == nil && setup.customElementsResolver == nil)
        }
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
        let first = setup.begin(viewId: "v1", types: ["review_card"], protocol: 1)
        let firstSession = try #require(setup.session)
        let passed = Box<[AnyObject?]>([])
        let stale = try await setup.load(ticket: first, isHostCurrent: { true }, load: { resolver in
            passed.value.append(resolver as AnyObject?)
            _ = setup.begin(viewId: "v1", types: ["review_card"], protocol: 1)
            return FakeConfiguration()
        }, release: { $0.released += 1 })
        #expect(stale == nil)
        #expect(passed.value.first.flatMap { $0 } === firstSession.resolver as AnyObject)
        #expect(!firstSession.isOpen && !setup.isCurrent(first))

        // The host dropped or reconfigured itself while loading.
        let second = setup.begin(viewId: "v1", types: ["review_card"], protocol: 1)
        let dropped = try await setup.load(ticket: second, isHostCurrent: { false }, load: { _ in FakeConfiguration() }, release: { $0.released += 1 })
        #expect(dropped == nil)

        // A newer host fenced this session under the same view id.
        let third = setup.begin(viewId: "v1", types: ["review_card"], protocol: 1)
        let other = AdaptyPluginFlowSetup(sessions: harness.sessions)
        let fenced = try await setup.load(ticket: third, isHostCurrent: { true }, load: { _ in
            _ = other.begin(viewId: "v1", types: ["review_card"], protocol: 1)
            return FakeConfiguration()
        }, release: { $0.released += 1 })
        #expect(fenced == nil && !setup.isCurrent(third))

        // Current: registered and kept until the setup ends.
        let fourth = setup.begin(viewId: "v1", types: ["review_card"], protocol: 1)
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
        let claimant: ObjectIdentifier
        do {
            let ticket = setup.begin(viewId: "v1", types: ["review_card"], protocol: 1)
            let session = try #require(setup.session as? HostedElementSession)
            model = try #require(try await setup.load(
                ticket: ticket,
                isHostCurrent: { true },
                load: { AdaptyUICustomElementsViewModel(customElementsResolver: $0) },
                release: { $0.releaseHostedElements() }
            ))
            #expect(model.customElementsResolver as AnyObject === session.resolver as AnyObject)
            guard case let .hosted(factory, owner) = model.resolveCustomElement(type: "review_card", id: "r", context: harness.fixture.context()) else {
                Issue.record("the declared type is not claimed")
                return
            }
            claimant = owner
            attachment = model.hostedElements.attach(occurrence, claimant: owner, factory: factory, context: harness.fixture.context(), hostWidth: 320)
            harness.frames.tick()
            #expect(session.records().count == 1)
            weakSession = session
            composite = session.resolver as AnyObject
        }

        setup.end()
        #expect(attachment.isRetired && attachment.isDisposed && attachment.surrenderReason == nil)
        #expect(model.hostedElements.peek(occurrence) == nil)
        harness.frames.tick()
        #expect(weakSession == nil)
        // The registry's view model keeps the composite: its identity cannot be reused while the latches live.
        #expect(composite != nil)

        // A new setup of the host gets its own composite and registry.
        let next = setup.begin(viewId: "v1", types: ["review_card"], protocol: 1)
        let nextModel = try #require(try await setup.load(
            ticket: next,
            isHostCurrent: { true },
            load: { AdaptyUICustomElementsViewModel(customElementsResolver: $0) },
            release: { $0.releaseHostedElements() }
        ))
        guard case let .hosted(_, nextClaimant) = nextModel.resolveCustomElement(type: "review_card", id: "r", context: harness.fixture.context()) else {
            Issue.record("the declared type is not claimed")
            return
        }
        #expect(nextClaimant != claimant)
        #expect(nextModel.hostedElements !== model.hostedElements)
        setup.end()
    }

    // MARK: - Late paths on a real UIBuilder registry

    @Test("a late attach to a closed or fenced session is inert on a real registry attachment")
    func lateAttachToAnEndedSessionIsInert() async throws {
        for fence in [false, true] {
            let harness = try Harness()
            defer { harness.restore() }
            _ = try await harness.callFixture("subscribe-no-host.json")
            let probe = RegistryProbe()
            let session = try harness.open()
            let (factory, claimant) = try harness.claim(session)

            let replacement: HostedElementSession? = fence ? try harness.open() : nil
            if !fence { session.close() }
            harness.frames.tick()
            let eventsBefore = harness.handler.events.count

            // UIBuilder runs a factory it got before the session ended; the session ends the attachment inside `attached`.
            let attachment = probe.registry.attach(harness.occurrence, claimant: claimant, factory: factory, context: harness.fixture.context(), hostWidth: 320)
            #expect(attachment.isRetired && attachment.surrenderReason == nil, "fence \(fence)")
            #expect(probe.registry.surrenderedClaimants(of: harness.occurrence).isEmpty)
            #expect(attachment.beginBinding(child: UIView()) == nil)
            #expect(await attachment.send(["n": 1]) == .detached)
            #expect(!attachment.isReady)
            try await settle()
            #expect(probe.latched.value == 0 && probe.deadlines.value == 0 && probe.dispatched.value == 0)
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
        let (factory, claimant) = try harness.claim(session)
        let composite = try #require(session.resolver as? AdaptyUIHostedElements)

        harness.sessions.closeRuntime()
        let attachment = probe.registry.attach(harness.occurrence, claimant: claimant, factory: factory, context: harness.fixture.context(), hostWidth: 320)
        #expect(attachment.isRetired && attachment.surrenderReason == .rendererUnavailable)
        #expect(probe.registry.surrenderedClaimants(of: harness.occurrence) == [claimant])

        try await settle()
        #expect(probe.latched.value == 1)
        #expect(attachment.isDisposed && probe.registry.peek(harness.occurrence) == nil)
        #expect(probe.deadlines.value == 0 && probe.dispatched.value == 0)
        // Latched: the composite no longer claims this occurrence.
        if case .hosted = composite.resolution(
            type: "review_card",
            id: "r",
            context: harness.fixture.context(),
            surrendered: probe.registry.surrenderedClaimants(of: harness.occurrence)
        ) {
            Issue.record("a latched composite claimed again")
        }
    }

    @Test("a send enqueues before a later fence in the same turn (dispatched); a send after the fence is detached")
    func sendThenFenceInTheSameTurn() async throws {
        let harness = try Harness()
        defer { harness.restore() }
        let probe = RegistryProbe()
        let session = try harness.open()
        let (factory, claimant) = try harness.claim(session)
        _ = probe.registry.attach(harness.occurrence, claimant: claimant, factory: factory, context: harness.fixture.context(), hostWidth: 320)
        let key = SlotKey(epoch: session.epoch, handle: try #require(session.records().first?.handle))

        let child = UIView()
        let binding = try #require(session.beginBinding(key, child: child))
        binding.mountPoint.addSubview(child)
        binding.didMount()

        // Control: a bound, enabled slot dispatches at once.
        #expect(await harness.send(session, key, ["n": 1]) == .accepted)
        #expect(probe.dispatched.value == 1)

        let result = Box<AdaptySlotSendResult?>(nil)
        session.send(key, payload: ["n": 2]) { result.value = $0 }
        // Enqueued synchronously (FIFO): a bound, enabled slot dispatched it before the fence.
        #expect(result.value == .accepted)
        #expect(probe.dispatched.value == 2)
        _ = try harness.open()
        let late = Box<AdaptySlotSendResult?>(nil)
        session.send(key, payload: ["n": 3]) { late.value = $0 }
        #expect(late.value == .detached)
        #expect(probe.dispatched.value == 2)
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
    var result: AdaptySlotSendResult = .accepted
    /// Sends wait for `releaseHeld()`.
    var holds = false
    private(set) var sent: [[String: any Sendable]] = []
    private(set) var surrenders: [AdaptySlotFailure] = []
    private(set) var retireCount = 0
    private var held: [@MainActor (AdaptySlotSendResult) -> Void] = []

    var heldCount: Int { held.count }
    private var isEnded: Bool { retireCount > 0 || !surrenders.isEmpty }

    func beginBinding(child _: UIView) -> (any AdaptySlotBinding)? {
        isEnded ? nil : FakeBinding()
    }

    func send(_ payload: [String: any Sendable], completion: @escaping @MainActor (AdaptySlotSendResult) -> Void) {
        guard !isEnded else { return completion(.detached) }
        sent.append(payload)
        if holds { held.append(completion) } else { completion(result) }
    }

    func releaseHeld() {
        let completions = held
        held = []
        completions.forEach { $0(result) }
    }

    func surrender(_ reason: AdaptySlotFailure) {
        surrenders.append(reason)
    }

    func retire() {
        retireCount += 1
    }
}

@MainActor
private final class FakeConfiguration {
    var released = 0
}

/// A bare UIBuilder registry with recording timers and script hand-off.
@MainActor
private final class RegistryProbe {
    let registry = AdaptyUIHostedElementRegistry()
    let deadlines = Box(0)
    let dispatched = Box(0)
    let latched = Box(0)

    init() {
        let deadlines = deadlines
        let dispatched = dispatched
        let latched = latched
        registry.deadlineSchedule = { _, _ in
            deadlines.value += 1
            return {}
        }
        // Live clock and timer: a send that is wrongly held settles timed_out instead of hanging.
        registry.sendEnvironment = HostedSendEnvironment(
            now: HostedSendEnvironment.live.now,
            schedule: HostedSendEnvironment.live.schedule,
            dispatch: { _, _ in
                dispatched.value += 1
                return .accepted
            }
        )
        registry.onSurrenderLatched = { latched.value += 1 }
    }
}

@MainActor
private final class Harness {
    static let visible = AdaptySlotVisibility(visible: true, interactive: true)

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
        AdaptySlotOffer(
            token: token,
            kind: .bounded,
            maxWidthPoints: 240,
            displayScale: 3,
            proposedHeightPoints: nil,
            widthSource: .parent,
            direction: .leftToRight
        )
    }

    /// The plugin entry point the way RN calls it: the method apart from the arguments.
    func call(_ method: String, _ args: Any) async throws -> Any {
        let data = try JSONSerialization.data(withJSONObject: args)
        return try JSONSerialization.jsonObject(with: await AdaptyPlugin.execute(method: method, withJson: data))
    }

    /// A fixture's request, method included, through the plugin entry point.
    func callFixture(_ name: String) async throws -> (Any, String) {
        let data = await AdaptyPlugin.execute(withJson: try Fixtures.body(name))
        return (try JSONSerialization.jsonObject(with: data), String(decoding: data, as: UTF8.self))
    }

    func open(_ viewId: String = "v1", types: Set<String> = ["review_card"]) throws -> HostedElementSession {
        try #require(try sessions.open(viewId: viewId, types: types, protocol: 1) as? HostedElementSession)
    }

    /// Attaches through the session's real lookup → factory → renderer path.
    func attach(_ session: HostedElementSession, _ attachment: FakeAttachment) throws -> PluginSlotRenderer {
        let factory = try #require(session.lookup("review_card", "r"))
        let renderer = try #require(factory() as? PluginSlotRenderer)
        renderer.attached(attachment, context: fixture.context(), visibility: Self.visible)
        return renderer
    }

    /// The composite's real hosted claim.
    func claim(_ session: HostedElementSession) throws -> (AdaptyHostedFactory, ObjectIdentifier) {
        let composite = try #require(session.resolver as? AdaptyUIHostedElements)
        guard case let .hosted(factory, claimant) = composite.resolution(type: "review_card", id: "r", context: fixture.context()) else {
            throw ClaimError()
        }
        return (factory, claimant)
    }

    func send(_ session: some PluginElementSession, _ key: SlotKey, _ payload: [String: any Sendable]) async -> AdaptySlotSendResult {
        await withCheckedContinuation { continuation in
            session.send(key, payload: payload) { continuation.resume(returning: $0) }
        }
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
              "localizations": [{ "id": "en", "strings": [{ "id": "title", "value": ["Reviews"] }] }]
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
