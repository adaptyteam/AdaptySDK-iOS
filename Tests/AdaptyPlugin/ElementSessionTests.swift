//
//  ElementSessionTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) @testable import AdaptyPlugin
@testable import AdaptyUIBuilder
import Foundation
import SwiftUI
import Testing
import UIKit

/// Plugin element sessions and subscriptions (D7) with fake attachments, a fake frame scheduler and
/// real UIBuilder contexts projected by `SlotProjection`.
@Suite("Plugin element sessions")
@MainActor
struct ElementSessionTests {
    // MARK: - D7 cases

    @Test("subscribing before any host returns the no-host set")
    func subscribeBeforeHostReturnsNoHostSet() throws {
        let harness = try Harness()
        let set = harness.sessions.subscribe(viewId: "v", subscriptionId: "s") { _ in }
        #expect(set == SlotSetV1(viewId: "v", epoch: nil, version: 0, slots: []))
        #expect(set.epoch == nil && set.version == 0 && set.slots.isEmpty)
        #expect(harness.frames.posted == 0)
    }

    @Test("a host opened and closed between two frames publishes its empty set under its own epoch")
    func closeBeforeFirstPublicationUsesItsOwnEpoch() throws {
        let harness = try Harness()
        let log = EmitLog()
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: log.record)

        let a = try harness.open("v")
        harness.frames.tick()
        try harness.attach(a)
        harness.frames.tick()
        #expect(log.sets.map(\.epoch) == [1, 1])

        // B opens and closes before the next frame; A is fenced meanwhile.
        let b = try harness.open("v")
        b.close()
        harness.frames.tick()
        let last = try #require(log.sets.last)
        #expect(last.epoch == 2, "the close is published under B's epoch, not A's")
        #expect(last.slots.isEmpty)
        #expect(last.supersedes(log.sets[0]))
        #expect(log.sets.count == 3)
    }

    @Test("an older (epoch, version) never replaces a newer one")
    func reorderedSnapshotsNeverRollBack() throws {
        let harness = try Harness()
        let log = EmitLog()
        let initial = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: log.record)

        let a = try harness.open("v")
        harness.frames.tick()
        let (_, rendererA) = try harness.attach(a)
        harness.frames.tick()
        rendererA.offer(Harness.offer(token: 1))
        harness.frames.tick()
        let b = try harness.open("v")
        harness.frames.tick()
        try harness.attach(b)
        harness.frames.tick()
        b.close()
        harness.frames.tick()
        // A late close of the fenced host publishes nothing.
        a.close()
        harness.frames.tick()

        try #require(log.sets.count == 6)
        #expect(log.sets.map(\.epoch) == [1, 1, 1, 2, 2, 2])
        #expect(log.sets.map(\.version) == [1, 2, 3, 1, 2, 3])
        // A closed host with no replacement: `slots: []` under its own epoch, version bumped.
        #expect(log.sets.last?.slots == [])

        // Every delivered set strictly supersedes the previous one.
        let delivered = [initial] + log.sets
        for (older, newer) in zip(delivered, delivered.dropFirst()) {
            #expect(newer.supersedes(older))
            #expect(!older.supersedes(newer))
        }
        // A consumer keeping only superseding sets ends at the newest one in any arrival order.
        func consume(_ sets: [SlotSetV1]) -> SlotSetV1 {
            sets.reduce(initial) { current, next in next.supersedes(current) ? next : current }
        }
        let newest = try #require(log.sets.last)
        #expect(consume(log.sets) == newest)
        #expect(consume(log.sets.reversed()) == newest)
        #expect(consume([log.sets[3], log.sets[0], log.sets[5], log.sets[2], log.sets[1], log.sets[4]]) == newest)

        // The rule itself: null below every epoch, a newer epoch wins whatever its version.
        let noHost = SlotSetV1(viewId: "v", epoch: nil, version: 0, slots: [])
        #expect(SlotSetV1(viewId: "v", epoch: 0, version: 0, slots: []).supersedes(noHost))
        #expect(SlotSetV1(viewId: "v", epoch: 2, version: 1, slots: []).supersedes(SlotSetV1(viewId: "v", epoch: 1, version: 9, slots: [])))
        #expect(!SlotSetV1(viewId: "v", epoch: 1, version: 3, slots: []).supersedes(SlotSetV1(viewId: "v", epoch: 1, version: 3, slots: [])))
    }

    @Test("re-subscribing with the same id keeps one observer")
    func resubscribeSameIdIsIdempotent() throws {
        let harness = try Harness()
        let first = EmitLog(), second = EmitLog()
        let a = try harness.open("v")
        harness.frames.tick()

        let reply1 = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: first.record)
        let reply2 = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: second.record)
        #expect(reply1 == reply2)
        #expect(harness.sessions.subscriptionCount == 1)

        try harness.attach(a)
        harness.frames.tick()
        #expect(first.sets.isEmpty)
        #expect(second.sets.map(\.version) == [2])

        // Re-subscribing with no change in between emits nothing more.
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: second.record)
        harness.frames.tick()
        #expect(second.sets.count == 1)
    }

    @Test("re-subscribing returns the newest set, an unpublished change included, with no duplicate after")
    func resubscribeReturnsNewestSet() throws {
        let harness = try Harness()
        let mine = EmitLog(), other = EmitLog()
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: mine.record)
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "t", emit: other.record)
        let a = try harness.open("v")
        let (_, renderer) = try harness.attach(a)
        harness.frames.tick()
        #expect(mine.sets.map(\.version) == [1])

        // A change still waiting for its frame.
        renderer.offer(Harness.offer(token: 7))
        let reply = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: mine.record)
        #expect(reply.epoch == a.epoch && reply.version == 2)
        #expect(reply.slots.first?.offer?.token == 7)

        harness.frames.tick()
        // No duplicate for the re-subscriber; the frame still delivers it to the others.
        #expect(mine.sets.map(\.version) == [1])
        #expect(other.sets.map(\.version) == [1, 2])
        #expect(other.sets.last == reply)
    }

    @Test("a replacement fences its predecessor; the predecessor's epoch never reappears")
    func replacementFencesPredecessor() throws {
        let harness = try Harness()
        let log = EmitLog()
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: log.record)

        // A attaches one slot and is still waiting for its configuration: its lookup handed out a
        // factory whose renderer has not attached yet.
        let a = try harness.open("v")
        let (attachedA, rendererA) = try harness.attach(a)
        let oldKey = try #require(rendererA.key)
        let lateFactory = try #require(a.lookup("rating", "late"))
        harness.frames.tick()

        let b = try harness.open("v")
        #expect(!a.isOpen && b.isOpen)
        #expect(a.bind(oldKey, child: UIView()) == nil)
        #expect(attachedA.retireCount == 1 && attachedA.surrenderCount == 0)
        // The declared type stays claimed by the fenced session; another one is not.
        #expect(a.lookup("rating", "hero") != nil)
        #expect(a.lookup("other", "hero") == nil)

        // A's configuration completes after B opened: the late renderer gets no handle and its
        // attachment ends at once; A's late close publishes nothing.
        let lateRenderer = lateFactory()
        let lateAttachment = FakeAttachment()
        lateRenderer.attached(lateAttachment, context: harness.fixture.context())
        #expect(lateAttachment.retireCount == 1)
        #expect((lateRenderer as? PluginSlotRenderer)?.handle == nil)
        a.close()
        #expect(b.isOpen)

        let (attachedB, _) = try harness.attach(b)
        harness.frames.tick()

        let firstB = try #require(log.sets.firstIndex { $0.epoch == b.epoch })
        #expect(log.sets[firstB...].allSatisfy { $0.epoch == b.epoch })
        let last = try #require(log.sets.last)
        #expect(last.epoch == b.epoch && last.slots.count == 1)
        #expect(harness.sessions.current(viewId: "v") === b)
        #expect(attachedB.retireCount == 0)
        #expect(harness.frames.pending.isEmpty)
    }

    @Test("a send to a stale key is rejected and reaches no attachment")
    func staleKeySendIsRejected() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        let (attachedA, rendererA) = try harness.attach(a)
        let keyA = try #require(rendererA.key)

        let b = try harness.open("v")
        let (attachedB, rendererB) = try harness.attach(b)
        let keyB = try #require(rendererB.key)
        // Handles are scoped per epoch: B reuses A's handle under its own epoch.
        #expect(keyA.handle == keyB.handle && keyA.epoch != keyB.epoch)

        // A's key, sent through the current session (the router's path) and through A itself.
        #expect(!b.send(keyA, payload: ["probe": "A"]))
        #expect(!a.send(keyA, payload: ["probe": "A"]))
        #expect(!b.send(SlotKey(epoch: b.epoch, handle: "unknown"), payload: [:]))
        #expect(attachedA.sent.isEmpty && attachedB.sent.isEmpty)

        // B's own key goes to B's attachment only.
        #expect(b.send(keyB, payload: ["probe": "B"]))
        #expect(attachedB.sent.count == 1 && attachedB.sent.first?["probe"] as? String == "B")
        #expect(attachedA.sent.isEmpty)

        // After a surrender the key is stale too.
        b.surrender(keyB)
        #expect(!b.send(keyB, payload: ["probe": "B"]))
        #expect(attachedB.sent.count == 1)
    }

    @Test("a repeated or stale surrender does not reach the attachment again")
    func repeatSurrenderReachesTheAttachmentOnce() throws {
        let harness = try Harness()
        let log = EmitLog()
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: log.record)
        let a = try harness.open("v")
        let (attachment, renderer) = try harness.attach(a)
        let (other, otherRenderer) = try harness.attach(a, id: "second")
        harness.frames.tick()
        let key = try #require(renderer.key)

        a.surrender(SlotKey(epoch: a.epoch + 1, handle: key.handle))
        #expect(attachment.surrenderCount == 0)

        a.surrender(key)
        a.surrender(key)
        #expect(attachment.surrenderCount == 1)
        // The UIBuilder disposal after the surrender is a no-op for the session.
        renderer.disposed()

        harness.frames.tick()
        #expect(log.sets.last?.slots.map(\.handle) == [otherRenderer.key?.handle].compactMap { $0 })
        #expect(other.surrenderCount == 0)
    }

    @Test("closing the runtime surrenders live attachments and releases every route and subscription")
    func closeRuntimeReleasesEverything() throws {
        let harness = try Harness()
        let log = EmitLog()
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: log.record)
        _ = harness.sessions.subscribe(viewId: "w", subscriptionId: "t", emit: log.record)
        let a = try harness.open("v")
        let w = try harness.open("w")
        let (attachedA, rendererA) = try harness.attach(a)
        let (attachedW, _) = try harness.attach(w)
        let (gone, goneRenderer) = try harness.attach(w, id: "gone")
        w.surrender(try #require(goneRenderer.key))
        let lateFactory = try #require(a.lookup("rating", "late"))
        #expect(harness.frames.pending.count == 1)

        harness.sessions.closeRuntime()

        // Runtime loss: renderer-dependent occurrences fall back (surrender), never a bare retire.
        #expect(attachedA.surrenderCount == 1 && attachedA.retireCount == 0)
        #expect(attachedW.surrenderCount == 1 && attachedW.retireCount == 0)
        #expect(gone.surrenderCount == 1)
        #expect(harness.frames.pending.isEmpty)
        #expect(harness.sessions.subscriptionCount == 0)
        #expect(harness.sessions.routeCount == 0)
        #expect(harness.sessions.attachmentCount == 0)
        #expect(!a.isOpen && !w.isOpen)
        #expect(a.lookup("rating", "hero") != nil)
        #expect(a.lookup("other", "hero") == nil)
        #expect(harness.sessions.current(viewId: "v") == nil)

        // Nothing reaches the old listeners, the old keys are stale, a late attach falls back.
        harness.frames.tick()
        #expect(log.sets.isEmpty)
        #expect(!a.send(try #require(rendererA.key), payload: [:]))
        let late = FakeAttachment()
        lateFactory().attached(late, context: harness.fixture.context())
        #expect(late.surrenderCount == 1 && late.retireCount == 0)
        a.close()
        #expect(harness.frames.pending.isEmpty)

        // The next runtime starts from the no-host set with a newer epoch.
        #expect(harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: log.record).epoch == nil)
        let next = try harness.open("v")
        #expect(next.epoch > w.epoch)
    }

    @Test("at most one publication per frame for the whole registry")
    func atMostOnePublicationPerFrame() throws {
        let harness = try Harness()
        let log = EmitLog()
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: log.record)
        _ = harness.sessions.subscribe(viewId: "w", subscriptionId: "t", emit: log.record)

        let a = try harness.open("v")
        let w = try harness.open("w")
        let (_, first) = try harness.attach(a)
        let (_, second) = try harness.attach(a, id: "second")
        try harness.attach(w)
        first.offer(Harness.offer(token: 1))
        second.offer(Harness.offer(token: 1))
        #expect(harness.frames.posted == 1)
        harness.frames.tick()
        #expect(log.sets.map(\.viewId).sorted() == ["v", "w"])
        #expect(log.sets.first { $0.viewId == "v" }?.version == 1)
        #expect(log.sets.first { $0.viewId == "v" }?.slots.count == 2)

        // A change that is not material posts no frame.
        first.offer(Harness.offer(token: 1))
        first.update(context: harness.fixture.context())
        second.offer(Harness.offer(token: 1))
        #expect(harness.frames.posted == 1)

        // Attach and dispose within one frame: the set is unchanged, nothing is published.
        let (_, transient) = try harness.attach(a, id: "transient")
        transient.disposed()
        #expect(harness.frames.posted == 2)
        harness.frames.tick()
        #expect(log.sets.count == 2)

        // A content change bumps the version once, however many changes the frame holds.
        try harness.fixture.setRating(5)
        first.update(context: harness.fixture.context())
        first.offer(Harness.offer(token: 2))
        second.offer(Harness.offer(token: 3))
        #expect(harness.frames.posted == 3)
        harness.frames.tick()
        let v = try #require(log.sets.last)
        #expect(v.viewId == "v" && v.version == 2)
        #expect(v.slots.first?.contentVersion == 2)
        #expect(v.slots.first?.context.bindings["rating"] == .number(5))

        // A change made while emitting goes to the next frame.
        let reentrant = EmitLog()
        reentrant.onEmit = { _ in first.offer(Harness.offer(token: 4)) }
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: reentrant.record)
        second.offer(Harness.offer(token: 5))
        harness.frames.tick()
        #expect(reentrant.sets.map(\.version) == [3])
        #expect(harness.frames.pending.count == 1)
        reentrant.onEmit = nil
        harness.frames.tick()
        #expect(reentrant.sets.map(\.version) == [3, 4])
    }

    @Test("a takeover by a node with another payload, and back, reaches the slot")
    func takeoverDeliversTheOwnersDeclaration() async throws {
        let harness = try Harness()
        let log = EmitLog()
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: log.record)
        let session = try harness.open("v", types: ["rating"])
        let flow = try TwoNodeFlow(resolver: session.resolver)

        func slot(payload: String) async throws -> SlotRecordV1? {
            for _ in 0 ..< 150 {
                flow.layout()
                harness.frames.tick()
                if log.sets.last?.slots.first?.context.payload == payload { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(log.sets.last?.slots.count == 1)
            return log.sets.last?.slots.first
        }

        let first = try #require(try await slot(payload: "A"))
        #expect(first.context.payload == "A" && first.contentVersion == 1)

        flow.model.showsSecond = true
        let second = try #require(try await slot(payload: "B"))
        #expect(second.context.payload == "B" && second.contentVersion == 2)
        #expect(second.handle == first.handle)

        flow.model.showsSecond = false
        let back = try #require(try await slot(payload: "A"))
        #expect(back.context.payload == "A" && back.contentVersion == 3)
        #expect(back.handle == first.handle)
    }

    // MARK: - Extra cases

    @Test("the resolver is one stable composite that claims the declared types through the real host")
    func resolverClaimsDeclaredTypesThroughTheRealHost() throws {
        let harness = try Harness()
        let log = EmitLog()
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: log.record)
        let session = try harness.open("v", types: ["rating"])
        let resolver = try #require(session.resolver as? AdaptyUIHostedElements)
        #expect(session.resolver as AnyObject === resolver)

        try harness.fixture.setRating(4)
        guard case let .hosted(factory) = resolver.resolution(type: "rating", id: "hero", context: harness.fixture.context()) else {
            Issue.record("the declared type is not claimed")
            return
        }
        // An undeclared type is not claimed by the session.
        #expect(session.lookup("other", "hero") == nil)
        if case .hosted = resolver.resolution(type: "other", id: "hero", context: harness.fixture.context()) {
            Issue.record("an undeclared type was claimed")
        }

        // A real UIBuilder attachment feeds the session with the projected live context.
        let registry = AdaptyUIHostedElementRegistry()
        let occurrence = HostedElementOccurrence(screenInstanceId: harness.fixture.screen.id, navigatorId: "root", customType: "rating", customId: "hero")
        let attachment = registry.attach(occurrence, factory: factory, context: harness.fixture.context(), hostWidth: 320)
        harness.frames.tick()
        let record = try #require(log.sets.last?.slots.first)
        #expect(record.customType == "rating" && record.customId == "hero")
        #expect(record.context == SlotContextV1(
            payload: #"{"variant":"compact"}"#,
            strings: ["title": "Reviews"],
            bindings: ["rating": .number(4)],
            assets: [:],
            isEnabled: true
        ))
        #expect(record.contentVersion == 1)

        try harness.fixture.setRating(5)
        _ = registry.attach(occurrence, factory: factory, context: harness.fixture.context(), hostWidth: 320)
        harness.frames.tick()
        #expect(log.sets.last?.slots.first?.contentVersion == 2)
        #expect(log.sets.last?.slots.first?.context.bindings["rating"] == .number(5))

        // Closing the session retires the real attachment (no fallback latch).
        session.close()
        #expect(attachment.isRetired && !registry.isSurrendered(occurrence))
        harness.frames.tick()
        #expect(log.sets.last?.slots == [] && log.sets.last?.epoch == session.epoch)

        // Runtime loss surrenders a real attachment.
        let next = try harness.open("v", types: ["rating"])
        let nextResolver = try #require(next.resolver as? AdaptyUIHostedElements)
        guard case let .hosted(nextFactory) = nextResolver.resolution(type: "rating", id: "hero", context: harness.fixture.context()) else {
            Issue.record("the declared type is not claimed")
            return
        }
        let nextRegistry = AdaptyUIHostedElementRegistry()
        let live = nextRegistry.attach(occurrence, factory: nextFactory, context: harness.fixture.context(), hostWidth: 320)
        harness.sessions.closeRuntime()
        #expect(live.isRetired && nextRegistry.isSurrendered(occurrence))
    }

    @Test("a live key binds through its attachment; a stale key does not")
    func bindRoutesToTheAttachment() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        let (attachment, renderer) = try harness.attach(a)
        let key = try #require(renderer.key)
        let child = UIView()

        let binding = try #require(a.bind(key, child: child))
        #expect(attachment.boundChildren.count == 1 && attachment.boundChildren.first === child)
        let inner = try #require(attachment.bindings.first)
        #expect(binding.isBound)
        binding.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 3)
        #expect(inner.samples.map(\.token) == [3] && inner.samples.first?.size == CGSize(width: 80, height: 40))
        binding.unbind()
        #expect(!binding.isBound && !inner.isBound)

        #expect(a.bind(SlotKey(epoch: a.epoch + 1, handle: key.handle), child: child) == nil)
        a.close()
        #expect(a.bind(key, child: child) == nil)
        #expect(attachment.boundChildren.count == 1)
    }

    @Test("handles are opaque, valid on the wire and unique within an epoch")
    func handlesAreOpaqueAndUniquePerEpoch() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        var handles: [String] = []
        for index in 0 ..< 40 {
            let (_, renderer) = try harness.attach(a, id: "e\(index)")
            handles.append(try #require(renderer.key?.handle))
        }
        #expect(Set(handles).count == handles.count)
        #expect(handles.allSatisfy(SlotWire.isValidHandle))
    }

    @Test("open without types changes nothing")
    func openWithoutTypesChangesNothing() throws {
        let harness = try Harness()
        #expect(harness.sessions.open(viewId: "v", types: []) == nil)
        #expect(harness.sessions.routeCount == 0 && harness.frames.posted == 0)

        let session = try harness.open("v")
        #expect(harness.sessions.open(viewId: "v", types: []) == nil)
        #expect(session.isOpen && harness.sessions.current(viewId: "v") === session)
    }

    @Test("epochs are process-monotonic across registries")
    func epochsAreProcessMonotonic() throws {
        let first = HostedElementSessions(scheduler: FakeFrames())
        let second = HostedElementSessions(scheduler: FakeFrames())
        let e1 = try #require(first.open(viewId: "v", types: ["rating"])).epoch
        let e2 = try #require(second.open(viewId: "v", types: ["rating"])).epoch
        let e3 = try #require(first.open(viewId: "w", types: ["rating"])).epoch
        #expect(e1 >= 1 && e2 > e1 && e3 > e2)
        #expect(e3 <= SlotWire.maxCounter)
    }

    @Test("an emit that changes the registry does not make another subscriber miss its set")
    func reentrantEmitDoesNotStarveOthers() throws {
        let harness = try Harness()
        let first = EmitLog(), second = EmitLog(), dropped = EmitLog()
        first.onEmit = { _ in
            harness.sessions.unsubscribe(subscriptionId: "s")
            harness.sessions.unsubscribe(subscriptionId: "u")
            _ = try? harness.open("x")
        }
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: first.record)
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "t", emit: second.record)
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "u", emit: dropped.record)
        let a = try harness.open("v")
        try harness.attach(a)
        harness.frames.tick()
        #expect(first.sets.count == 1)
        #expect(second.sets.count == 1 && second.sets.first == first.sets.first)
        // A subscription removed by an earlier listener gets nothing.
        #expect(dropped.sets.isEmpty)
        #expect(harness.sessions.subscriptionCount == 1)
        // The registry change made by the listener waits for the next frame.
        #expect(harness.frames.pending.count == 1)
    }

    @Test("an unobserved closed host is forgotten; a new subscriber starts at null")
    func unobservedClosedRouteIsPruned() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        try harness.attach(a)
        harness.frames.tick()
        a.close()
        harness.frames.tick()
        #expect(harness.sessions.routeCount == 0)
        #expect(harness.sessions.subscribe(viewId: "v", subscriptionId: "s") { _ in }.epoch == nil)
        harness.sessions.unsubscribe(subscriptionId: "s")
        harness.sessions.unsubscribe(subscriptionId: "s")
        #expect(harness.sessions.routeCount == 0)
    }

    // MARK: - Fallback of an ended session

    @Test("after a runtime loss a declared type never reaches the global resolver")
    func runtimeLossKeepsDeclaredTypesFromTheGlobalResolver() async throws {
        let global = ServingResolver()
        try await withGlobalResolver(global) {
            let sessions = HostedElementSessions(scheduler: FakeFrames())
            weak var released: HostedElementSession?
            let flow: FallbackFlow
            do {
                let session = try #require(sessions.open(viewId: "v", types: ["rating"]) as? HostedElementSession)
                flow = try FallbackFlow(resolver: session.resolver)
                released = session
                try await flow.waitUntil { session.records().count == 1 && flow.usable == ["cta:hero"] }
                sessions.closeRuntime()
            }
            try await flow.waitUntil { flow.usable == ["cta:hero"] }
            #expect(released == nil)

            guard case .hosted = flow.resolve() else {
                Issue.record("the declared type is not claimed")
                return
            }
            flow.model.otherScreen = true
            await flow.settle()
            // The new occurrence was claimed, ended at once and cleaned up.
            #expect(flow.attachment == nil)
            #expect(flow.usable == ["cta:hero"])
            #expect(global.asked["rating:hero"] == nil)
        }
    }

    @Test("a ready slot of a fenced session shows its fallback while it stays mounted")
    func readySlotShowsFallbackAfterFenceWhileStillMounted() async throws {
        let global = ServingResolver()
        try await withGlobalResolver(global) {
            let sessions = HostedElementSessions(scheduler: FakeFrames())
            let a = try #require(sessions.open(viewId: "v", types: ["rating"]) as? HostedElementSession)
            let flow = try FallbackFlow(resolver: a.resolver)
            try await flow.waitUntil { a.records().count == 1 }

            let key = SlotKey(epoch: a.epoch, handle: try #require(a.records().first?.handle))
            let child = UIButton(frame: CGRect(x: 0, y: 0, width: 80, height: 40))
            child.accessibilityIdentifier = "content:hero"
            let binding = try #require(a.bind(key, child: child))
            binding.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
            try await flow.waitUntil { flow.usable == ["content:hero"] }
            let made = global.made["cta:hero", default: 0]

            _ = sessions.open(viewId: "v", types: ["rating"])
            try await flow.waitUntil { flow.usable == ["cta:hero"] }
            await flow.settle()
            #expect(global.made["cta:hero", default: 0] == made + 1)
            #expect(child.superview == nil)
            #expect(global.asked["rating:hero"] == nil)
        }
    }

    @Test("the display-link scheduler runs a block once on a later frame and can cancel it")
    func displayLinkSchedulerRunsOnceAndCancels() async throws {
        let scheduler = DisplayLinkFrameScheduler()
        let runs = Box(0), cancelledRuns = Box(0)
        _ = scheduler.postFrame { runs.value += 1 }
        let cancel = scheduler.postFrame { cancelledRuns.value += 1 }
        cancel()
        #expect(runs.value == 0)
        try await Task.sleep(for: .milliseconds(300))
        #expect(runs.value == 1)
        #expect(cancelledRuns.value == 0)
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
    private(set) var pending: [(id: Int, block: @MainActor () -> Void)] = []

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

@MainActor
private final class EmitLog {
    private(set) var sets: [SlotSetV1] = []
    var onEmit: (@MainActor (SlotSetV1) -> Void)?

    func record(_ set: SlotSetV1) {
        sets.append(set)
        onEmit?(set)
    }
}

@MainActor
private final class FakeBinding: AdaptySlotBinding {
    private(set) var isBound = true
    private(set) var samples: [(size: CGSize, token: Int64)] = []
    func submitMeasuredSize(_ points: CGSize, forOffer token: Int64) { samples.append((points, token)) }
    func unbind() { isBound = false }
}

@MainActor
private final class FakeAttachment: AdaptySlotAttachment {
    private(set) var retireCount = 0
    private(set) var surrenderCount = 0
    private(set) var sent: [[String: any Sendable]] = []
    private(set) var boundChildren: [UIView] = []
    private(set) var bindings: [FakeBinding] = []

    private var isEnded: Bool { retireCount > 0 || surrenderCount > 0 }

    func bind(child: UIView) -> (any AdaptySlotBinding)? {
        guard !isEnded else { return nil }
        boundChildren.append(child)
        bindings.append(FakeBinding())
        return bindings.last
    }

    func send(_ payload: [String: any Sendable]) -> Bool {
        guard !isEnded else { return false }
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

/// The global resolver: serves every type, the declared ones too, and counts what it was asked.
@MainActor
private final class ServingResolver: AdaptyUICustomElementsResolver {
    private(set) var asked: [String: Int] = [:]
    /// Platform views created for the served content.
    private(set) var made: [String: Int] = [:]

    func view(forType type: String, id: String, context _: AdaptyUICustomElementContext) -> AnyView? {
        asked["\(type):\(id)", default: 0] += 1
        let identifier = "\(type):\(id)"
        return AnyView(MarkerView(identifier: identifier) { self.made[identifier, default: 0] += 1 }
            .frame(width: 100, height: 30))
    }
}

private struct MarkerView: UIViewRepresentable {
    let identifier: String
    let onMake: @MainActor () -> Void

    func makeUIView(context _: Context) -> UIButton {
        onMake()
        let button = UIButton(type: .system)
        button.setTitle(identifier, for: .normal)
        button.accessibilityIdentifier = identifier
        return button
    }

    func updateUIView(_: UIButton, context _: Context) {}
}

@MainActor
private final class TwoNodeModel: ObservableObject {
    @Published var showsSecond = false
}

/// Two rendered declarations of `rating:hero` with payloads "A" and "B".
@MainActor
private final class TwoNodeFlow {
    let model = TwoNodeModel()
    private var window: UIWindow!

    init(resolver: any AdaptyUICustomElementsResolver) throws {
        let fixture = try SessionContextFixture()
        let configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "element-session-two-node-test",
            viewConfiguration: fixture.viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil,
            customElementsResolver: resolver
        )
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = UIHostingController(rootView: TwoNodeRoot(
            model: model,
            configuration: configuration,
            screen: fixture.screen
        ))
        window.makeKeyAndVisible()
        layout()
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    func layout() {
        window.rootViewController?.view.setNeedsLayout()
        window.rootViewController?.view.layoutIfNeeded()
    }
}

private struct TwoNodeRoot: View {
    @ObservedObject var model: TwoNodeModel
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let screen: VS.ScreenInstance

    private func element(_ payload: String) -> AdaptyUICustomElementView {
        .init(VC.CustomElement(id: "hero", type: "rating", assets: nil, strings: nil, bindings: nil, payload: payload, fallback: nil))
    }

    var body: some View {
        VStack {
            element("A")
            if model.showsSecond { element("B") }
        }
        .frame(width: 320, height: 200, alignment: .topLeading)
        .withScreenInstance(screen)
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

@MainActor
private final class FallbackModel: ObservableObject {
    /// Another screen instance: a new occurrence.
    @Published var otherScreen = false
}

/// A rendered flow: `rating:hero` with the authored `cta:hero` fallback and `resolver` as its
/// per-flow resolver.
@MainActor
private final class FallbackFlow {
    let model = FallbackModel()
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let screen: VC.Screen
    private var window: UIWindow!

    init(resolver: any AdaptyUICustomElementsResolver) throws {
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "screens": {
                "main": {
                  "content": {
                    "type": "custom", "custom_id": "hero", "custom_type": "rating",
                    "fallback": { "type": "custom", "custom_id": "hero", "custom_type": "cta" }
                  }
                }
              }
            }
            """,
            configuration: .init(device: .phone)
        )
        let viewConfiguration = try schema.extractUIConfiguration(
            id: "element-session-fallback-test",
            withLocaleId: "en",
            envoriment: .elementSessionTest
        )
        configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "element-session-fallback-test",
            viewConfiguration: viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil,
            customElementsResolver: resolver
        )
        screen = try #require(viewConfiguration.screens["main"])
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = UIHostingController(rootView: FallbackRoot(
            model: model,
            configuration: configuration,
            screen: screen
        ))
        window.makeKeyAndVisible()
        window.rootViewController?.view.layoutIfNeeded()
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    func instance(other: Bool) -> VS.ScreenInstance {
        Self.instance(of: screen, other: other)
    }

    static func instance(of screen: VC.Screen, other: Bool) -> VS.ScreenInstance {
        VS.ScreenInstance(
            id: other ? "screen-instance-2" : "screen-instance",
            navigatorId: "root",
            configuration: screen,
            contextPath: ["Screens", "main"]
        )
    }

    var attachment: HostedSlotAttachment? {
        configuration.customElementsViewModel.hostedElements.peek(
            HostedElementOccurrence(screenInstanceId: instance(other: model.otherScreen).id, navigatorId: "root", customType: "rating", customId: "hero")
        )
    }

    func resolve() -> CustomElementResolution {
        let element = VC.CustomElement(id: "hero", type: "rating", assets: nil, strings: nil, bindings: nil, payload: nil, fallback: nil)
        let context = AdaptyUICustomElementContext(
            element: element,
            screen: instance(other: false),
            colorScheme: .light,
            showsDebugPlaceholders: false,
            isEnabled: true,
            stateRevision: 0,
            assetsViewModel: configuration.assetsViewModel,
            stateViewModel: configuration.stateViewModel,
            productsViewModel: configuration.productsViewModel,
            tagResolverViewModel: configuration.tagResolverViewModel
        )
        return configuration.customElementsViewModel.resolveCustomElement(type: "rating", id: "hero", context: context)
    }

    func settle() async {
        for _ in 0 ..< 5 {
            window.rootViewController?.view.setNeedsLayout()
            window.rootViewController?.view.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    func waitUntil(sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async throws {
        for _ in 0 ..< 150 where !condition() {
            window.rootViewController?.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(condition(), sourceLocation: sourceLocation)
    }

    /// Identifiers of the marked views a user can see and reach, sorted.
    var usable: [String] {
        func views(_ root: UIView) -> [UIView] { [root] + root.subviews.flatMap(views) }
        return views(window).compactMap { view in
            guard let id = view.accessibilityIdentifier, view.window === window else { return nil }
            var current: UIView? = view
            while let node = current {
                if node.isHidden || node.alpha < 0.01 || node.accessibilityElementsHidden || !node.isUserInteractionEnabled {
                    return nil
                }
                current = node.superview
            }
            return view.bounds.isEmpty ? nil : id
        }.sorted()
    }
}

private struct FallbackRoot: View {
    @ObservedObject var model: FallbackModel
    // Not the flow itself: it holds the window, which would keep both alive.
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let screen: VC.Screen

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AdaptyUIElementView(screen.content, screenHolderBuilder: { EmptyView() })
        }
        .frame(width: 320, height: 200, alignment: .topLeading)
        .withElementPool(screen.poolElements)
        .environmentObject(AdaptyUIEventBus())
        .withScreenInstance(FallbackFlow.instance(of: screen, other: model.otherScreen))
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

@MainActor
private struct Harness {
    let frames: FakeFrames
    let fixture: SessionContextFixture
    let sessions: HostedElementSessions

    init() throws {
        let frames = FakeFrames()
        let epochs = EpochCounter()
        self.frames = frames
        fixture = try SessionContextFixture()
        sessions = HostedElementSessions(scheduler: frames, nextEpoch: { epochs.next() })
    }

    static func offer(token: Int64) -> AdaptySlotOffer {
        AdaptySlotOffer(token: token, maxWidthPoints: 240, direction: .leftToRight)
    }

    func open(_ viewId: String, types: Set<String> = ["rating"]) throws -> HostedElementSession {
        try #require(sessions.open(viewId: viewId, types: types) as? HostedElementSession)
    }

    /// Attaches one slot through the session's real lookup → factory → renderer path.
    @discardableResult
    func attach(_ session: HostedElementSession, type: String = "rating", id: String = "hero") throws -> (FakeAttachment, PluginSlotRenderer) {
        let factory = try #require(session.lookup(type, id))
        let renderer = try #require(factory() as? PluginSlotRenderer)
        let attachment = FakeAttachment()
        renderer.attached(attachment, context: fixture.context())
        return (attachment, renderer)
    }
}

private extension PluginSlotRenderer {
    var key: SlotKey? {
        guard let handle, let epoch = session?.epoch else { return nil }
        return SlotKey(epoch: epoch, handle: handle)
    }
}

/// A real UIBuilder context of one element `rating`/`hero` with a global binding and a string.
@MainActor
private struct SessionContextFixture {
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let viewConfiguration: AdaptyUIConfiguration
    let element: VC.CustomElement
    let screen: VS.ScreenInstance

    private static let rating = VC.Variable(path: ["rating"], setter: nil, scope: .global, converter: nil)

    init() throws {
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "screens": {
                "main": {
                  "content": { "type": "custom", "custom_id": "hero", "custom_type": "rating" }
                }
              },
              "localizations": [{ "id": "en", "strings": [{ "id": "title", "value": ["Reviews"] }] }]
            }
            """,
            configuration: .init(device: .phone)
        )
        let viewConfiguration = try schema.extractUIConfiguration(
            id: "element-session-test",
            withLocaleId: "en",
            envoriment: .elementSessionTest
        )
        self.viewConfiguration = viewConfiguration
        configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "element-session-test",
            viewConfiguration: viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil
        )
        element = VC.CustomElement(
            id: "hero",
            type: "rating",
            assets: [:],
            strings: ["title": .stringId("title", nil)],
            bindings: ["rating": Self.rating],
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
    static let elementSessionTest = Self(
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
