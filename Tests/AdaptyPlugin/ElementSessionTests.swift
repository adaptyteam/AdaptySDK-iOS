//
//  ElementSessionTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) @testable import AdaptyPlugin
@_spi(AdaptyCustomElementsHosting) @testable import AdaptyUIBuilder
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
        let (attachedA, _) = try harness.attach(a)
        let lateFactory = try #require(a.lookup("rating", "late"))
        harness.frames.tick()

        let b = try harness.open("v")
        #expect(!a.isOpen && b.isOpen)
        #expect(attachedA.retireCount == 1 && attachedA.surrenders.isEmpty)
        #expect(a.lookup("rating", "hero") == nil)

        // A's configuration completes after B opened: the late renderer gets no handle and its
        // attachment ends at once; A's late close publishes nothing.
        let lateRenderer = lateFactory()
        let lateAttachment = FakeAttachment()
        lateRenderer.attached(lateAttachment, context: harness.fixture.context(), visibility: Harness.visible)
        #expect(lateAttachment.retireCount == 1)
        #expect((lateRenderer as? PluginSlotRenderer)?.handle == nil)
        a.close()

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

    @Test("a send to a stale key settles detached at once and reaches no attachment")
    func staleHandleSendIsDetached() async throws {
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
        let results = Box<[AdaptySlotSendResult]>([])
        b.send(keyA, payload: ["probe": "A"]) { results.value.append($0) }
        a.send(keyA, payload: ["probe": "A"]) { results.value.append($0) }
        b.send(SlotKey(epoch: b.epoch, handle: "unknown"), payload: [:]) { results.value.append($0) }
        // Settled synchronously, before `send` returns.
        #expect(results.value == [.detached, .detached, .detached])
        #expect(attachedA.sent.isEmpty && attachedB.sent.isEmpty)

        // B's own key goes to B's attachment only.
        let status = await harness.send(b, keyB, ["probe": "B"])
        #expect(status == .accepted)
        #expect(attachedB.sent.count == 1 && attachedB.sent.first?["probe"] as? String == "B")
        #expect(attachedA.sent.isEmpty)

        // After a surrender the key is stale too.
        #expect(b.surrender(keyB, reason: .rendererFailed))
        results.value = []
        b.send(keyB, payload: ["probe": "B"]) { results.value.append($0) }
        #expect(results.value == [.detached])
        #expect(attachedB.sent.count == 1)
    }

    @Test("a repeated surrender returns false and does not reach the attachment again")
    func repeatSurrenderReturnsFalse() throws {
        let harness = try Harness()
        let log = EmitLog()
        _ = harness.sessions.subscribe(viewId: "v", subscriptionId: "s", emit: log.record)
        let a = try harness.open("v")
        let (attachment, renderer) = try harness.attach(a)
        let (other, otherRenderer) = try harness.attach(a, id: "second")
        harness.frames.tick()
        let key = try #require(renderer.key)

        #expect(!a.surrender(SlotKey(epoch: a.epoch + 1, handle: key.handle), reason: .rendererFailed))
        #expect(attachment.surrenders.isEmpty)

        #expect(a.surrender(key, reason: .rendererFailed))
        #expect(attachment.surrenders == [.rendererFailed])
        #expect(!a.surrender(key, reason: .rendererFailed))
        #expect(!a.surrender(key, reason: .unsupportedContent))
        #expect(attachment.surrenders == [.rendererFailed])
        // The UIBuilder disposal after the surrender is a no-op for the session.
        renderer.disposed()

        harness.frames.tick()
        #expect(log.sets.last?.slots.map(\.handle) == [otherRenderer.key?.handle].compactMap { $0 })
        #expect(other.surrenders.isEmpty)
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
        #expect(w.surrender(try #require(goneRenderer.key), reason: .rendererFailed))
        let lateFactory = try #require(a.lookup("rating", "late"))
        #expect(harness.frames.pending.count == 1)

        harness.sessions.closeRuntime()

        // D4 runtime loss: renderer-dependent occurrences fall back (surrender), never a bare retire.
        #expect(attachedA.surrenders == [.rendererUnavailable] && attachedA.retireCount == 0)
        #expect(attachedW.surrenders == [.rendererUnavailable] && attachedW.retireCount == 0)
        #expect(gone.surrenders == [.rendererFailed])
        #expect(harness.frames.pending.isEmpty)
        #expect(harness.sessions.subscriptionCount == 0)
        #expect(harness.sessions.routeCount == 0)
        #expect(harness.sessions.attachmentCount == 0)
        #expect(!a.isOpen && !w.isOpen)
        #expect(a.lookup("rating", "hero") == nil)
        #expect(harness.sessions.current(viewId: "v") == nil)

        // Nothing reaches the old listeners, the old keys are stale, a late attach falls back.
        harness.frames.tick()
        #expect(log.sets.isEmpty)
        let results = Box<[AdaptySlotSendResult]>([])
        a.send(try #require(rendererA.key), payload: [:]) { results.value.append($0) }
        #expect(results.value == [.detached])
        let late = FakeAttachment()
        lateFactory().attached(late, context: harness.fixture.context(), visibility: Harness.visible)
        #expect(late.surrenders == [.rendererUnavailable])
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
        second.visibilityChanged(AdaptySlotVisibility(visible: false, interactive: false))
        #expect(harness.frames.posted == 1)
        harness.frames.tick()
        #expect(log.sets.map(\.viewId).sorted() == ["v", "w"])
        #expect(log.sets.first { $0.viewId == "v" }?.version == 1)
        #expect(log.sets.first { $0.viewId == "v" }?.slots.count == 2)

        // A change that is not material posts no frame.
        first.offer(Harness.offer(token: 1))
        first.update(context: harness.fixture.context())
        second.visibilityChanged(AdaptySlotVisibility(visible: false, interactive: false))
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
        guard case let .hosted(factory, claimant) = resolver.resolution(type: "rating", id: "hero", context: harness.fixture.context()) else {
            Issue.record("the declared type is not claimed")
            return
        }
        #expect(claimant == ObjectIdentifier(resolver))
        // An undeclared type is not claimed by the session; the process-global resolver is not read.
        #expect(session.lookup("other", "hero") == nil)
        if case let .hosted(_, other) = resolver.resolution(type: "other", id: "hero", context: harness.fixture.context()), other == claimant {
            Issue.record("an undeclared type was claimed")
        }

        // A real UIBuilder attachment feeds the session with the projected live context.
        let registry = AdaptyUIHostedElementRegistry()
        let occurrence = HostedElementOccurrence(screenInstanceId: harness.fixture.screen.id, customType: "rating", customId: "hero")
        let attachment = registry.attach(occurrence, claimant: claimant, factory: factory, context: harness.fixture.context(), hostWidth: 320)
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
        _ = registry.attach(occurrence, claimant: claimant, factory: factory, context: harness.fixture.context(), hostWidth: 320)
        harness.frames.tick()
        #expect(log.sets.last?.slots.first?.contentVersion == 2)
        #expect(log.sets.last?.slots.first?.context.bindings["rating"] == .number(5))

        // Closing the session retires the real attachment (no fallback latch).
        session.close()
        #expect(attachment.isRetired && attachment.surrenderReason == nil)
        harness.frames.tick()
        #expect(log.sets.last?.slots == [] && log.sets.last?.epoch == session.epoch)

        // Runtime loss surrenders a real attachment with renderer_unavailable.
        let next = try harness.open("v", types: ["rating"])
        let nextResolver = try #require(next.resolver as? AdaptyUIHostedElements)
        guard case let .hosted(nextFactory, nextClaimant) = nextResolver.resolution(type: "rating", id: "hero", context: harness.fixture.context()) else {
            Issue.record("the declared type is not claimed")
            return
        }
        let nextRegistry = AdaptyUIHostedElementRegistry()
        let live = nextRegistry.attach(occurrence, claimant: nextClaimant, factory: nextFactory, context: harness.fixture.context(), hostWidth: 320)
        harness.sessions.closeRuntime()
        #expect(live.isRetired && live.surrenderReason == .rendererUnavailable)
    }

    @Test("a live key binds through its attachment; a stale key does not")
    func beginBindingRoutesToTheAttachment() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        let (attachment, renderer) = try harness.attach(a)
        let key = try #require(renderer.key)
        let child = UIView()

        let binding = a.beginBinding(key, child: child)
        #expect(binding != nil)
        #expect(attachment.boundChildren.count == 1 && attachment.boundChildren.first === child)
        #expect(a.beginBinding(SlotKey(epoch: a.epoch + 1, handle: key.handle), child: child) == nil)
        a.close()
        #expect(a.beginBinding(key, child: child) == nil)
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

    @Test("open rejects an unsupported protocol; the setup variant returns nil and opens nothing")
    func openRejectsUnsupportedProtocol() throws {
        let harness = try Harness()
        #expect(throws: PluginElementSessionError.unsupportedProtocol(2)) {
            try harness.sessions.open(viewId: "v", types: ["rating"], protocol: 2)
        }
        #expect(harness.sessions.openForSetup(viewId: "v", types: [], protocol: 1) == nil)
        #expect(harness.sessions.openForSetup(viewId: "v", types: ["rating"], protocol: nil) == nil)
        #expect(harness.sessions.openForSetup(viewId: "v", types: ["rating"], protocol: 2) == nil)
        #expect(harness.sessions.routeCount == 0)
        #expect(harness.frames.posted == 0)

        let session = try #require(harness.sessions.openForSetup(viewId: "v", types: ["rating"], protocol: 1))
        #expect(session.isOpen && session.viewId == "v")
        #expect(harness.sessions.current(viewId: "v") === session)
    }

    @Test("epochs are process-monotonic across registries")
    func epochsAreProcessMonotonic() throws {
        let first = HostedElementSessions(scheduler: FakeFrames())
        let second = HostedElementSessions(scheduler: FakeFrames())
        let e1 = try first.open(viewId: "v", types: ["rating"], protocol: 1).epoch
        let e2 = try second.open(viewId: "v", types: ["rating"], protocol: 1).epoch
        let e3 = try first.open(viewId: "w", types: ["rating"], protocol: 1).epoch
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
    let mountPoint = UIView()
    func didMount() {}
    func submitMeasuredSize(_: CGSize, forOffer _: Int64) {}
    func releaseBinding() {}
}

@MainActor
private final class FakeAttachment: AdaptySlotAttachment {
    private(set) var retireCount = 0
    private(set) var surrenders: [AdaptySlotFailure] = []
    private(set) var sent: [[String: any Sendable]] = []
    private(set) var boundChildren: [UIView] = []
    var result: AdaptySlotSendResult = .accepted

    private var isEnded: Bool { retireCount > 0 || !surrenders.isEmpty }

    func beginBinding(child: UIView) -> (any AdaptySlotBinding)? {
        guard !isEnded else { return nil }
        boundChildren.append(child)
        return FakeBinding()
    }

    func send(_ payload: [String: any Sendable], completion: @escaping @MainActor (AdaptySlotSendResult) -> Void) {
        guard !isEnded else { return completion(.detached) }
        sent.append(payload)
        completion(result)
    }

    func surrender(_ reason: AdaptySlotFailure) {
        surrenders.append(reason)
    }

    func retire() {
        retireCount += 1
    }
}

@MainActor
private struct Harness {
    static let visible = AdaptySlotVisibility(visible: true, interactive: true)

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

    func open(_ viewId: String, types: Set<String> = ["rating"]) throws -> HostedElementSession {
        try #require(try sessions.open(viewId: viewId, types: types, protocol: 1) as? HostedElementSession)
    }

    /// Attaches one slot through the session's real lookup → factory → renderer path.
    @discardableResult
    func attach(_ session: HostedElementSession, type: String = "rating", id: String = "hero") throws -> (FakeAttachment, PluginSlotRenderer) {
        let factory = try #require(session.lookup(type, id))
        let renderer = try #require(factory() as? PluginSlotRenderer)
        let attachment = FakeAttachment()
        renderer.attached(attachment, context: fixture.context(), visibility: Self.visible)
        return (attachment, renderer)
    }

    func send(_ session: some PluginElementSession, _ key: SlotKey, _ payload: [String: any Sendable]) async -> AdaptySlotSendResult {
        await withCheckedContinuation { continuation in
            session.send(key, payload: payload) { continuation.resume(returning: $0) }
        }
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
