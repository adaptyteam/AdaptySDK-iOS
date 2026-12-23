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

/// Plugin element sessions and their lists with fake attachments, a fake frame scheduler and
/// real UIBuilder contexts projected by `SlotProjection`.
@Suite("Plugin element sessions")
@MainActor
struct ElementSessionTests {
    // MARK: - Lists

    @Test("without a session a request returns an empty list with a new version and keeps nothing")
    func currentSlotsWithoutASessionIsEmpty() throws {
        let harness = try Harness()
        #expect(harness.sessions.currentSlots(viewId: "v") == SlotSetV1(viewId: "v", version: 1, slots: []))
        #expect(harness.sessions.currentSlots(viewId: "v") == SlotSetV1(viewId: "v", version: 2, slots: []))
        #expect(harness.sessions.routeCount == 0 && harness.frames.posted == 0)
    }

    @Test("a session without slots sends nothing; its first empty list keeps its version")
    func openWithoutSlotsSendsNothing() throws {
        let harness = try Harness()
        _ = try harness.open("v")
        harness.frames.tick()
        #expect(harness.log.sets.isEmpty)
        #expect(harness.sessions.currentSlots(viewId: "v").version == 1)
        #expect(harness.sessions.currentSlots(viewId: "v").version == 1)
    }

    @Test("the version alone orders the lists of a view across its sessions")
    func versionsOrderListsAcrossSessions() throws {
        let harness = try Harness()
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
        a.close()
        harness.frames.tick()

        let sets = harness.log.sets
        #expect(sets.map(\.version) == [2, 3, 4, 5, 6])
        #expect(sets.map(\.slots.count) == [1, 1, 0, 1, 0])

        // A consumer keeping the higher version ends at the newest list in any arrival order.
        func consume(_ sets: [SlotSetV1]) -> SlotSetV1? {
            sets.reduce(nil) { current, next in next.version > (current?.version ?? 0) ? next : current }
        }
        try #require(sets.count == 5)
        #expect(consume(sets)?.version == 6)
        #expect(consume(sets.reversed())?.version == 6)
        #expect(consume([sets[3], sets[0], sets[4], sets[2], sets[1]])?.version == 6)
    }

    @Test("a replacement opened and closed between two frames sends one empty list")
    func replacementClosedBetweenFramesSendsAnEmptyList() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        try harness.attach(a)
        harness.frames.tick()
        #expect(harness.log.sets.map(\.version) == [2])

        let b = try harness.open("v")
        b.close()
        harness.frames.tick()
        #expect(harness.log.sets.count == 2)
        #expect(harness.log.sets.last == SlotSetV1(viewId: "v", version: 3, slots: []))
    }

    @Test("a request returns the newest list; the due event still carries it")
    func currentSlotsReturnsTheNewestListAndKeepsTheEvent() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        let (_, renderer) = try harness.attach(a)
        harness.frames.tick()
        #expect(harness.log.sets.map(\.version) == [2])

        renderer.offer(Harness.offer(token: 7))
        let reply = harness.sessions.currentSlots(viewId: "v")
        #expect(reply.version == 3 && reply.slots.first?.offer?.token == 7)
        #expect(harness.log.sets.count == 1)

        harness.frames.tick()
        #expect(harness.log.sets.map(\.version) == [2, 3])
        #expect(harness.log.sets.last == reply)
        harness.frames.tick()
        #expect(harness.log.sets.count == 2)
    }

    @Test("requests between changes: the frame sends the newest list only")
    func getThenChangeBeforeFrameEmitsOnlyLatest() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        let (_, renderer) = try harness.attach(a)
        #expect(harness.sessions.currentSlots(viewId: "v").version == 2)
        renderer.offer(Harness.offer(token: 7))
        #expect(harness.sessions.currentSlots(viewId: "v").version == 3)
        renderer.offer(Harness.offer(token: 8))
        harness.frames.tick()
        #expect(harness.log.sets.map(\.version) == [4])
        #expect(harness.log.sets.first?.slots.first?.offer?.token == 8)
    }

    @Test("a slot seen only in a reply is cleared by an empty list")
    func getOnlySlotThenClosePublishesEmpty() throws {
        let endings: [(String, (Harness, HostedElementSession, PluginSlotRenderer) throws -> Void)] = [
            ("close", { _, session, _ in session.close() }),
            ("dispose", { _, _, renderer in renderer.disposed() }),
            ("empty replacement", { harness, _, _ in _ = try harness.open("v") }),
        ]
        for (label, end) in endings {
            let harness = try Harness()
            let a = try harness.open("v")
            let (_, renderer) = try harness.attach(a)
            let reply = harness.sessions.currentSlots(viewId: "v")
            #expect(reply.version == 2 && reply.slots.count == 1, "\(label)")
            try end(harness, a, renderer)
            harness.frames.tick()
            #expect(harness.log.sets == [SlotSetV1(viewId: "v", version: 3, slots: [])], "\(label)")
        }
    }

    @Test("requests during a pending close return the empty list that the frame sends")
    func getDuringPendingClose() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        try harness.attach(a)
        harness.frames.tick()
        a.close()
        let empty = SlotSetV1(viewId: "v", version: 3, slots: [])
        #expect(harness.sessions.currentSlots(viewId: "v") == empty)
        #expect(harness.sessions.currentSlots(viewId: "v") == empty)
        harness.frames.tick()
        #expect(harness.log.sets.map(\.version) == [2, 3])
        #expect(harness.log.sets.last == empty)
        #expect(harness.sessions.routeCount == 0)
        #expect(harness.sessions.currentSlots(viewId: "v").version == 4)
    }

    @Test("an empty session that replaces an empty one sends nothing")
    func emptyReplacementIsSilent() throws {
        let harness = try Harness()
        _ = try harness.open("v")
        _ = try harness.open("v")
        harness.frames.tick()
        #expect(harness.log.sets.isEmpty)
        #expect(harness.sessions.currentSlots(viewId: "v").version == 1)
    }

    @Test("a session opened before the close was flushed takes the view over")
    func reopenBeforeCloseFlushUsesSuccessor() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        try harness.attach(a)
        harness.frames.tick()
        a.close()
        let b = try harness.open("v")
        let (_, rendererB) = try harness.attach(b)
        harness.frames.tick()
        #expect(harness.log.sets.map(\.version) == [2, 3])
        #expect(harness.log.sets.last?.slots.map(\.handle) == [try #require(rendererB.handle)])
        #expect(harness.sessions.current(viewId: "v") === b)
    }

    @Test("a runtime lost while a list is delivered drops the lists that are not sent yet")
    func runtimeLostDuringFirstEmitDropsRest() throws {
        let harness = try Harness()
        try harness.attach(harness.open("v"))
        try harness.attach(harness.open("w"))
        defer { harness.log.onEmit = nil }
        harness.log.onEmit = { _ in harness.sessions.closeRuntime() }
        harness.frames.tick()
        #expect(harness.log.sets.count == 1)
        #expect(harness.sessions.routeCount == 0)
        harness.frames.tick()
        #expect(harness.log.sets.count == 1)
    }

    @Test("a listener that changes the registry does not make another view miss its list")
    func reentrantListenerDoesNotStarveOtherViews() throws {
        let harness = try Harness()
        try harness.attach(harness.open("v"))
        try harness.attach(harness.open("w"))
        defer { harness.log.onEmit = nil }
        // Views are flushed in any order: act on the first list, the other view still waits then.
        harness.log.onEmit = { _ in
            guard harness.log.sets.count == 1 else { return }
            do { try harness.attach(harness.open("x")) } catch { Issue.record(error) }
        }
        harness.frames.tick()
        #expect(harness.log.sets.map(\.viewId).sorted() == ["v", "w"])
        // The change made by the listener waits for the next frame.
        #expect(harness.frames.pending.count == 1)
        harness.frames.tick()
        #expect(harness.log.sets.count == 3)
        #expect(harness.log.sets.last?.viewId == "x" && harness.log.sets.last?.slots.count == 1)
    }

    @Test("a closed view sends one empty list and is forgotten, also when nobody listens")
    func closedViewSendsOneEmptyListAndIsForgotten() throws {
        for listens in [true, false] {
            let harness = try Harness()
            if !listens { harness.sessions.onChanged = nil }
            let a = try harness.open("v")
            try harness.attach(a)
            harness.frames.tick()
            a.close()
            harness.frames.tick()
            #expect(harness.log.sets.map(\.version) == (listens ? [2, 3] : []))
            #expect(harness.log.sets.last?.slots.isEmpty != false)
            #expect(harness.sessions.routeCount == 0)
            harness.frames.tick()
            #expect(harness.log.sets.count == (listens ? 2 : 0))
        }
    }

    @Test("at most one list per view and frame")
    func atMostOnePublicationPerFrame() throws {
        let harness = try Harness()
        let log = harness.log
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
        #expect(log.sets.map(\.version) == [3, 4])
        #expect(log.sets.first { $0.viewId == "v" }?.slots.count == 2)

        // A change that is not material posts no frame.
        first.offer(Harness.offer(token: 1))
        first.update(context: harness.fixture.context())
        second.offer(Harness.offer(token: 1))
        #expect(harness.frames.posted == 1)

        // Attach and dispose within one frame: the list is unchanged, nothing is sent.
        let (_, transient) = try harness.attach(a, id: "transient")
        transient.disposed()
        #expect(harness.frames.posted == 2)
        harness.frames.tick()
        #expect(log.sets.count == 2)

        // However many changes the frame holds, one new version.
        try harness.fixture.setRating(5)
        first.update(context: harness.fixture.context())
        first.offer(Harness.offer(token: 2))
        second.offer(Harness.offer(token: 3))
        #expect(harness.frames.posted == 3)
        harness.frames.tick()
        let v = try #require(log.sets.last)
        #expect(log.sets.count == 3 && v.viewId == "v" && v.version == 5)
        #expect(v.slots.first?.contentVersion == 2)
        #expect(v.slots.first?.context.bindings["rating"] == .number(5))

        // A change made by the listener goes to the next frame.
        log.onEmit = { _ in first.offer(Harness.offer(token: 4)) }
        second.offer(Harness.offer(token: 5))
        harness.frames.tick()
        #expect(log.sets.map(\.version) == [3, 4, 5, 6])
        #expect(harness.frames.pending.count == 1)
        log.onEmit = nil
        harness.frames.tick()
        #expect(log.sets.map(\.version) == [3, 4, 5, 6, 7])
    }

    // MARK: - First offers

    @Test("the first offers of one pass share one list, sent without a frame")
    func firstOffersOfOnePassShareOneList() throws {
        let (harness, session) = try Harness.opened()
        let (_, first) = try harness.attach(session)
        let (_, second) = try harness.attach(session, id: "second")
        first.offer(Harness.offer(token: 1))
        second.offer(Harness.offer(token: 1))
        // The turns of the two attaches.
        harness.frames.runTurn()
        harness.frames.runTurn()
        #expect(harness.log.sets.isEmpty)

        harness.frames.runTurn()
        #expect(harness.log.sets.map(\.version) == [2])
        #expect(harness.log.sets.first?.slots.map { $0.offer?.maxWidth } == [240, 240])

        harness.frames.runTurns()
        harness.frames.runFrameOnly()
        #expect(harness.log.sets.count == 1)
    }

    @Test("a frame that something else asked for may announce the slot before its offer")
    func aPendingFrameMayAnnounceTheSlotWithoutItsOffer() throws {
        let (harness, session) = try Harness.opened()
        _ = try harness.open("w")
        let (_, renderer) = try harness.attach(session)
        harness.frames.runFrameOnly()
        #expect(harness.log.sets.count == 1)
        #expect(harness.log.sets.last?.slots.count == 1)
        #expect(harness.log.sets.last?.slots.first?.offer == nil)

        renderer.offer(Harness.offer(token: 1))
        harness.frames.runTurns()
        #expect(harness.log.sets.count == 2)
        #expect(harness.log.sets.last?.slots.first?.offer?.maxWidth == 240)
        harness.frames.runFrameOnly()
        #expect(harness.log.sets.count == 2)
    }

    @Test("an attach asks for its frame two turns later; a slot without an offer is announced on it")
    func attachAsksForItsFrameAfterTheSizingTurn() throws {
        let (harness, session) = try Harness.opened()
        let (_, renderer) = try harness.attach(session)
        harness.frames.runTurn()
        #expect(harness.frames.pending.isEmpty)
        harness.frames.runTurn()
        #expect(harness.frames.pending.count == 1)
        #expect(harness.log.sets.isEmpty)

        let reply = harness.sessions.currentSlots(viewId: "v")
        #expect(reply.slots.map(\.handle) == [try #require(renderer.handle)])
        harness.frames.runFrameOnly()
        #expect(harness.log.sets == [reply])
        #expect(harness.log.sets.first?.slots.first?.offer == nil)
    }

    @Test("a turn whose offer is already sent sends nothing, whatever the listener changed")
    func anOldTurnSendsNothing() throws {
        // 1. The listener changes the context.
        do {
            let (harness, session) = try Harness.opened()
            let (_, a) = try harness.attach(session)
            harness.frames.runTurns()
            a.offer(Harness.offer(token: 1))
            try harness.fixture.setRating(5)
            harness.log.onEmit = { _ in
                guard harness.log.sets.count == 1 else { return }
                a.update(context: harness.fixture.context())
            }
            defer { harness.log.onEmit = nil }
            harness.frames.runFrameOnly()
            #expect(harness.log.sets.count == 1)
            #expect(harness.log.sets.last?.slots.first?.offer?.token == 1)
            harness.frames.runTurns()
            #expect(harness.log.sets.count == 1)
            harness.frames.runFrameOnly()
            #expect(harness.log.sets.count == 2)
            #expect(harness.log.sets.last?.slots.first?.contentVersion == 2)
        }

        // 2. The listener attaches and offers B; the frame came before A's turn.
        do {
            let (harness, session) = try Harness.opened()
            let (_, a) = try harness.attach(session)
            harness.frames.runTurns()
            a.offer(Harness.offer(token: 1))
            let b = harness.addOnFirstList(to: session)
            defer { harness.log.onEmit = nil }
            harness.frames.runFrameOnly()
            #expect(harness.log.sets.count == 1)
            #expect(harness.log.sets.last?.slots.map { $0.offer?.token } == [1])
            harness.frames.runTurn()
            #expect(harness.log.sets.count == 1)
            harness.frames.runTurns()
            #expect(harness.log.sets.count == 2)
            #expect(harness.log.sets.last?.slots.map { $0.offer?.token } == [1, 1])
            #expect(harness.log.sets.last?.slots.last?.handle == (try #require(b.value?.handle)))
        }

        // 3. The same, but A's own turn sends A and C, and C's turn is the old one.
        do {
            let (harness, session) = try Harness.opened()
            let (_, a) = try harness.attach(session)
            let (_, c) = try harness.attach(session, id: "c")
            harness.frames.runTurns()
            a.offer(Harness.offer(token: 1))
            c.offer(Harness.offer(token: 1))
            let b = harness.addOnFirstList(to: session)
            defer { harness.log.onEmit = nil }
            harness.frames.runTurn()
            #expect(harness.log.sets.count == 1)
            #expect(harness.log.sets.last?.slots.map { $0.offer?.token } == [1, 1])
            harness.frames.runTurn()
            #expect(harness.log.sets.count == 1)
            harness.frames.runTurns()
            #expect(harness.log.sets.count == 2)
            #expect(harness.log.sets.last?.slots.map { $0.offer?.token } == [1, 1, 1])
            #expect(harness.log.sets.last?.slots.last?.handle == (try #require(b.value?.handle)))
        }
    }

    @Test("only the view with the first offer skips the frame; its later offers wait and coalesce")
    func laterChangesWaitForTheFrameAndOtherViewsKeepTheirs() throws {
        let (harness, session) = try Harness.opened()
        let log = harness.log
        let (_, other) = try harness.attach(harness.open("w"))
        other.offer(Harness.offer(token: 1))
        harness.frames.tick()
        let before = log.sets.count
        #expect(log.sets.last?.viewId == "w" && log.sets.last?.slots.first?.offer?.token == 1)

        let (_, renderer) = try harness.attach(session)
        renderer.offer(Harness.offer(token: 1))
        try harness.fixture.setRating(5)
        other.update(context: harness.fixture.context())
        harness.frames.runTurns()
        #expect(log.sets.dropFirst(before).map(\.viewId) == ["v"])
        #expect(log.sets.last?.slots.first?.offer?.token == 1)
        harness.frames.runFrameOnly()
        #expect(log.sets.dropFirst(before).map(\.viewId) == ["v", "w"])
        #expect(log.sets.last?.slots.first?.contentVersion == 2)

        renderer.offer(Harness.offer(token: 2))
        renderer.offer(Harness.offer(token: 3))
        #expect(harness.frames.turns.isEmpty)
        #expect(log.sets.count == before + 2)
        harness.frames.runFrameOnly()
        #expect(log.sets.count == before + 3)
        #expect(log.sets.last?.viewId == "v" && log.sets.last?.slots.first?.offer?.token == 3)
    }

    @Test("a first offer whose slot went away leaves the other changes to the frame")
    func aGoneFirstOfferLeavesOtherChangesToTheFrame() throws {
        for surrenders in [false, true] {
            let (harness, session) = try Harness.opened()
            let (_, a) = try harness.attach(session)
            a.offer(Harness.offer(token: 1))
            harness.frames.tick()
            let before = harness.log.sets.count
            #expect(harness.log.sets.last?.slots.first?.offer?.token == 1)

            let (_, b) = try harness.attach(session, id: "b")
            b.offer(Harness.offer(token: 1))
            if surrenders {
                session.surrender(try #require(b.handle))
            } else {
                b.disposed()
            }
            try harness.fixture.setRating(5)
            a.update(context: harness.fixture.context())
            harness.frames.runTurns()
            #expect(harness.log.sets.count == before, "surrenders: \(surrenders)")
            harness.frames.runFrameOnly()
            #expect(harness.log.sets.count == before + 1, "surrenders: \(surrenders)")
            #expect(harness.log.sets.last?.slots.map(\.handle) == [try #require(a.handle)])
            #expect(harness.log.sets.last?.slots.first?.contentVersion == 2)
        }
    }

    @Test("a session or a runtime that ends before the turn sends nothing")
    func endBeforeTheTurnSendsNothing() throws {
        for losesRuntime in [false, true] {
            let (harness, session) = try Harness.opened()
            let (_, renderer) = try harness.attach(session)
            renderer.offer(Harness.offer(token: 1))
            if losesRuntime {
                harness.sessions.closeRuntime()
            } else {
                session.close()
            }
            harness.frames.runTurns()
            if losesRuntime { #expect(harness.frames.pending.isEmpty) }
            harness.frames.runFrameOnly()
            #expect(harness.log.sets.isEmpty, "losesRuntime: \(losesRuntime)")
        }
    }

    @Test("the turns of a replaced session do not serve its successor")
    func aReplacementSendsItsOwnFirstOffer() throws {
        for losesRuntime in [false, true] {
            let (harness, old) = try Harness.opened()
            let (_, oldRenderer) = try harness.attach(old)
            oldRenderer.offer(Harness.offer(token: 1))
            if losesRuntime { harness.sessions.closeRuntime() }
            let next = try harness.open("v")
            let (_, renderer) = try harness.attach(next)
            renderer.offer(Harness.offer(token: 1))

            harness.frames.runTurn()
            harness.frames.runTurn()
            #expect(harness.log.sets.isEmpty, "losesRuntime: \(losesRuntime)")
            harness.frames.runTurns()
            #expect(harness.log.sets.count == 1, "losesRuntime: \(losesRuntime)")
            #expect(harness.log.sets.last?.slots.map(\.handle) == [try #require(renderer.handle)])
            #expect(harness.log.sets.last?.slots.first?.offer?.token == 1)
            harness.frames.runFrameOnly()
            #expect(harness.log.sets.count == 1, "losesRuntime: \(losesRuntime)")
            withExtendedLifetime(old) {}
        }
    }

    @Test("a request does not use up the fast send")
    func aRequestDoesNotUseUpTheFastSend() throws {
        do {
            let (harness, session) = try Harness.opened()
            let (_, renderer) = try harness.attach(session)
            renderer.offer(Harness.offer(token: 1))
            let reply = harness.sessions.currentSlots(viewId: "v")
            #expect(reply.version == 2 && reply.slots.first?.offer?.token == 1)
            harness.frames.runTurns()
            #expect(harness.log.sets == [reply])
            harness.frames.runFrameOnly()
            #expect(harness.log.sets.count == 1)
        }

        // The slot goes away after the reply: the frame clears it.
        let (harness, session) = try Harness.opened()
        let (_, renderer) = try harness.attach(session)
        renderer.offer(Harness.offer(token: 1))
        #expect(harness.sessions.currentSlots(viewId: "v").version == 2)
        renderer.disposed()
        harness.frames.runTurns()
        #expect(harness.log.sets.isEmpty)
        harness.frames.runFrameOnly()
        #expect(harness.log.sets == [SlotSetV1(viewId: "v", version: 3, slots: [])])
    }

    /// Real layout and main queue, fake frames: says nothing about a display link.
    @Test("a real flow: nothing is sent inside the layout, then one list has both widths, without a frame")
    func firstLayoutOfARealFlow() async throws {
        let (harness, session) = try Harness.opened()
        harness.frames.realTurns = true
        // What a frame would send when the attach asks for it.
        let atRequest = Box<SlotSetV1?>(nil)
        let turnsDone = Box(false)
        harness.frames.onPost = {
            guard atRequest.value == nil else { return }
            atRequest.value = harness.sessions.currentSlots(viewId: "v")
            // The list turns of both offers are queued already: this one runs behind them.
            DispatchQueue.main.async { turnsDone.value = true }
        }
        defer { harness.frames.onPost = nil }
        let flow = try TwoNodeFlow(resolver: session.resolver, secondId: "second")
        #expect(session.attachmentCount == 2, "attached and laid out in this turn")
        #expect(harness.log.sets.isEmpty)

        try await pollUntil { turnsDone.value }
        #expect(atRequest.value?.slots.map { $0.offer?.maxWidth } == [320, 320])
        #expect(harness.log.sets.map(\.version) == [2])
        #expect(harness.log.sets.first?.slots.map { $0.offer?.maxWidth } == [320, 320])
        #expect(harness.frames.pending.count == 1, "the frame of the attach has not run")
        withExtendedLifetime(flow) {}
    }

    // MARK: - Handles and sessions

    @Test("a replacement fences its predecessor; the predecessor never changes the list again")
    func replacementFencesPredecessor() throws {
        let harness = try Harness()

        // A attaches one slot and is still waiting for its configuration: its lookup handed out a
        // factory whose renderer has not attached yet.
        let a = try harness.open("v")
        let (attachedA, rendererA) = try harness.attach(a)
        let handleA = try #require(rendererA.handle)
        let lateFactory = try #require(a.lookup("rating", "late"))
        harness.frames.tick()

        let b = try harness.open("v")
        #expect(!a.isOpen && b.isOpen)
        #expect(a.bind(handleA, child: UIView()) == nil)
        #expect(attachedA.retireCount == 1 && attachedA.surrenderCount == 0)
        // The declared type stays claimed by the fenced session; another one is not.
        #expect(a.lookup("rating", "hero") != nil)
        #expect(a.lookup("other", "hero") == nil)

        // A's configuration completes after B opened: the late renderer gets no handle and its
        // attachment ends at once.
        let lateRenderer = lateFactory()
        let lateAttachment = FakeAttachment()
        lateRenderer.attached(lateAttachment, context: harness.fixture.context())
        #expect(lateAttachment.retireCount == 1)
        #expect((lateRenderer as? PluginSlotRenderer)?.handle == nil)

        let (attachedB, rendererB) = try harness.attach(b)
        harness.frames.tick()
        let sent = harness.log.sets
        #expect(sent.count == 2)
        #expect(sent.last?.slots.map(\.handle) == [try #require(rendererB.handle)])

        // A's late close sends nothing and leaves B current.
        a.close()
        #expect(harness.frames.pending.isEmpty)
        harness.frames.tick()
        #expect(harness.log.sets == sent)
        #expect(b.isOpen && harness.sessions.current(viewId: "v") === b)
        #expect(attachedA.retireCount == 1 && attachedB.retireCount == 0)
    }

    @Test("a send to a stale handle is rejected and reaches no attachment")
    func staleHandleSendIsRejected() throws {
        let harness = try Harness()
        let (attachedA, rendererA) = try harness.attach(harness.open("v"))
        let handleA = try #require(rendererA.handle)
        let (attachedB, rendererB) = try harness.attach(harness.open("v"))
        let handleB = try #require(rendererB.handle)
        #expect(handleA != handleB)

        #expect(!harness.sessions.send(handleA, payload: ["probe": "A"]))
        #expect(!harness.sessions.send("unknown", payload: [:]))
        #expect(attachedA.sent.isEmpty && attachedB.sent.isEmpty)

        // B's own handle goes to B's attachment only.
        #expect(harness.sessions.send(handleB, payload: ["probe": "B"]))
        #expect(attachedB.sent.count == 1 && attachedB.sent.first?["probe"] as? String == "B")
        #expect(attachedA.sent.isEmpty)

        // After a surrender the handle is stale too.
        harness.sessions.surrender(handleB)
        #expect(!harness.sessions.send(handleB, payload: ["probe": "B"]))
        #expect(attachedB.sent.count == 1)
    }

    @Test("a handle of the replaced session does not bind in the new one")
    func oldHandleDoesNotBindInTheNewSession() throws {
        let harness = try Harness()
        let (attachedA, rendererA) = try harness.attach(harness.open("v"))
        let b = try harness.open("v")
        let (attachedB, rendererB) = try harness.attach(b)
        let handleB = try #require(rendererB.handle)
        let binding = try #require(b.bind(handleB, child: UIView()))

        #expect(b.bind(try #require(rendererA.handle), child: UIView()) == nil)
        #expect(binding.isBound)
        #expect(attachedA.boundChildren.isEmpty && attachedB.boundChildren.count == 1)
    }

    @Test("a live handle of another view does not bind")
    func foreignLiveHandleCannotBindInOtherSession() throws {
        let harness = try Harness()
        let v = try harness.open("v"), w = try harness.open("w")
        let (attachedV, rendererV) = try harness.attach(v)
        let (attachedW, rendererW) = try harness.attach(w)
        let handleV = try #require(rendererV.handle), handleW = try #require(rendererW.handle)
        let bindingV = try #require(v.bind(handleV, child: UIView()))
        let bindingW = try #require(w.bind(handleW, child: UIView()))

        #expect(v.bind(handleW, child: UIView()) == nil)
        #expect(bindingV.isBound && bindingW.isBound)
        #expect(attachedV.boundChildren.count == 1 && attachedW.boundChildren.count == 1)
    }

    @Test("a surrender ends the slot of its own view only")
    func surrenderReachesOnlyItsOwnView() throws {
        let harness = try Harness()
        let (attachedV, rendererV) = try harness.attach(harness.open("v"))
        let (attachedW, rendererW) = try harness.attach(harness.open("w"))

        harness.sessions.surrender(try #require(rendererV.handle))
        #expect(attachedV.surrenderCount == 1 && attachedW.surrenderCount == 0)
        #expect(harness.sessions.send(try #require(rendererW.handle), payload: [:]))
        #expect(attachedW.sent.count == 1)
    }

    @Test("a repeated or stale surrender does not reach the attachment again")
    func repeatSurrenderReachesTheAttachmentOnce() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        let (attachment, renderer) = try harness.attach(a)
        let (other, otherRenderer) = try harness.attach(a, id: "second")
        harness.frames.tick()
        let handle = try #require(renderer.handle)

        harness.sessions.surrender("unknown")
        #expect(attachment.surrenderCount == 0)

        harness.sessions.surrender(handle)
        harness.sessions.surrender(handle)
        #expect(attachment.surrenderCount == 1)
        // The UIBuilder disposal after the surrender is a no-op for the session.
        renderer.disposed()

        harness.frames.tick()
        #expect(harness.log.sets.last?.slots.map(\.handle) == [try #require(otherRenderer.handle)])
        #expect(other.surrenderCount == 0)
    }

    @Test("closing the runtime surrenders live attachments and forgets every view")
    func closeRuntimeReleasesEverything() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        let w = try harness.open("w")
        let (attachedA, rendererA) = try harness.attach(a)
        let (attachedW, _) = try harness.attach(w)
        let (gone, goneRenderer) = try harness.attach(w, id: "gone")
        w.surrender(try #require(goneRenderer.handle))
        let lateFactory = try #require(a.lookup("rating", "late"))
        #expect(harness.frames.pending.count == 1)
        let lastVersion = harness.sessions.currentSlots(viewId: "v").version

        harness.sessions.closeRuntime()

        // Runtime loss: renderer-dependent occurrences fall back (surrender), never a bare retire.
        #expect(attachedA.surrenderCount == 1 && attachedA.retireCount == 0)
        #expect(attachedW.surrenderCount == 1 && attachedW.retireCount == 0)
        #expect(gone.surrenderCount == 1)
        #expect(harness.frames.pending.isEmpty)
        #expect(harness.sessions.routeCount == 0)
        #expect(harness.sessions.attachmentCount == 0)
        #expect(!a.isOpen && !w.isOpen)
        #expect(a.lookup("rating", "hero") != nil)
        #expect(a.lookup("other", "hero") == nil)
        #expect(harness.sessions.current(viewId: "v") == nil)

        // The waiting list is not sent, the old handles are stale, a late attach falls back.
        harness.frames.tick()
        #expect(harness.log.sets.isEmpty)
        let oldHandle = try #require(rendererA.handle)
        #expect(!harness.sessions.send(oldHandle, payload: [:]))
        let late = FakeAttachment()
        lateFactory().attached(late, context: harness.fixture.context())
        #expect(late.surrenderCount == 1 && late.retireCount == 0)
        a.close()
        #expect(harness.frames.pending.isEmpty)

        // The next runtime continues both counters.
        let empty = harness.sessions.currentSlots(viewId: "v")
        #expect(empty.slots.isEmpty && empty.version > lastVersion)
        let (_, nextRenderer) = try harness.attach(harness.open("v"))
        #expect(try #require(nextRenderer.handle) != oldHandle)
    }

    @Test("a node with another payload takes over only when the owner leaves, and its payload reaches the slot")
    func takeoverDeliversTheOwnersDeclaration() async throws {
        let harness = try Harness()
        let log = harness.log
        let session = try harness.open("v", types: ["rating"])
        let flow = try TwoNodeFlow(resolver: session.resolver)

        func settle() async throws {
            for _ in 0 ..< 10 {
                flow.layout()
                harness.frames.tick()
                try await Task.sleep(for: .milliseconds(20))
            }
        }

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

        // Without the promoted node's own update the payload stays that of the node that left, but only
        // once SwiftUI has begun to skip unchanged representables: observed 0.1-0.4 s after the first
        // render, sometimes later, and from then on in every round. Hence several rounds with a pause.
        for round in 1 ... 10 {
            // "A" and "B" take turns: the one that is not shown comes second and waits.
            let version = Int64(2 * round - 1)
            for (owner, next, step) in [("A", "B", Int64(0)), ("B", "A", 1)] {
                if next == "B" { flow.model.showsSecond = true } else { flow.model.showsFirst = true }
                try await settle()
                let waiting = try #require(log.sets.last?.slots.first)
                try #require(waiting.context.payload == owner && waiting.contentVersion == version + step, "round \(round)")

                if owner == "A" { flow.model.showsFirst = false } else { flow.model.showsSecond = false }
                let promoted = try #require(try await slot(payload: next))
                try #require(promoted.context.payload == next && promoted.contentVersion == version + step + 1, "round \(round)")
                #expect(promoted.handle == first.handle)
            }
        }
    }

    // MARK: - Extra cases

    @Test("the resolver is one stable composite that claims the declared types through the real host")
    func resolverClaimsDeclaredTypesThroughTheRealHost() throws {
        let harness = try Harness()
        let log = harness.log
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
        #expect(log.sets.last?.slots == [])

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

    @Test("a live handle binds through its attachment; a stale one does not")
    func bindRoutesToTheAttachment() throws {
        let harness = try Harness()
        let a = try harness.open("v")
        let (attachment, renderer) = try harness.attach(a)
        let handle = try #require(renderer.handle)
        let child = UIView()

        let binding = try #require(a.bind(handle, child: child))
        #expect(attachment.boundChildren.count == 1 && attachment.boundChildren.first === child)
        let inner = try #require(attachment.bindings.first)
        #expect(binding.isBound)
        binding.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 3)
        #expect(inner.samples.map(\.token) == [3] && inner.samples.first?.size == CGSize(width: 80, height: 40))
        binding.unbind()
        #expect(!binding.isBound && !inner.isBound)

        #expect(a.bind("unknown", child: child) == nil)
        a.close()
        #expect(a.bind(handle, child: child) == nil)
        #expect(attachment.boundChildren.count == 1)
    }

    @Test("handles are valid on the wire and never repeat in the process")
    func handlesAreUniqueInTheProcess() throws {
        let first = try Harness(counters: nil), second = try Harness(counters: nil)
        var handles: [String] = []
        func attachSome(_ harness: Harness, _ viewId: String) throws {
            let session = try harness.open(viewId)
            for index in 0 ..< 10 {
                let (_, renderer) = try harness.attach(session, id: "e\(index)")
                handles.append(try #require(renderer.handle))
            }
        }
        for harness in [first, second] {
            try attachSome(harness, "v")
            try attachSome(harness, "w")
        }
        try attachSome(first, "v")
        first.sessions.closeRuntime()
        try attachSome(first, "v")
        #expect(handles.count == 60 && Set(handles).count == 60)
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

    @Test("versions grow in the order the lists were written, across registries and runtimes")
    func versionsAreUniqueInTheProcess() throws {
        let first = try Harness(counters: nil), second = try Harness(counters: nil)
        var versions: [Int64] = []
        func write(_ harness: Harness, _ viewId: String) throws {
            let session = try harness.open(viewId)
            versions.append(harness.sessions.currentSlots(viewId: viewId).version)
            try harness.attach(session)
            versions.append(harness.sessions.currentSlots(viewId: viewId).version)
        }
        try write(first, "v")
        try write(second, "v")
        try write(first, "w")
        first.sessions.closeRuntime()
        versions.append(first.sessions.currentSlots(viewId: "v").version)
        try write(first, "v")
        try write(second, "w")
        #expect(versions.count == 11)
        #expect(zip(versions, versions.dropFirst()).allSatisfy { $0 < $1 }, "\(versions)")
        #expect(versions.allSatisfy { (1 ... SlotWire.maxCounter).contains($0) })
    }

    @Test("the last version of the wire range is used")
    func theLastVersionIsUsed() throws {
        let harness = try Harness(counters: SlotCounters(lastVersion: 9_007_199_254_740_990))
        let last = harness.sessions.currentSlots(viewId: "v")
        #expect(last.version == 9_007_199_254_740_991)
        #expect(try SlotWire.decode(SlotSetV1.self, from: SlotWire.encode(last)) == last)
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

            let handle = try #require(a.records().first?.handle)
            let child = UIButton(frame: CGRect(x: 0, y: 0, width: 80, height: 40))
            child.accessibilityIdentifier = "content:hero"
            let binding = try #require(a.bind(handle, child: child))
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
private final class FakeFrames: PluginFrameScheduler {
    private(set) var posted = 0
    private(set) var pending: [(id: Int, block: @MainActor () -> Void)] = []
    private(set) var turns: [@MainActor () -> Void] = []
    /// Turns go to the real main queue; frames stay fake.
    var realTurns = false
    /// Runs inside every request for a frame.
    var onPost: (@MainActor () -> Void)?

    func postFrame(_ block: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        posted += 1
        let id = posted
        pending.append((id, block))
        onPost?()
        return { [weak self] in self?.pending.removeAll { $0.id == id } }
    }

    func postTurn(_ block: @escaping @MainActor () -> Void) {
        if realTurns {
            DispatchQueue.main.async { block() }
        } else {
            turns.append(block)
        }
    }

    /// Exactly one turn, if there is one.
    func runTurn() {
        guard !turns.isEmpty else { return }
        turns.removeFirst()()
    }

    /// Turns until none is left, those posted meanwhile included.
    func runTurns() {
        while !turns.isEmpty { runTurn() }
    }

    /// One batch of frames; the turns stay.
    func runFrameOnly() {
        let batch = pending
        pending = []
        batch.forEach { $0.block() }
    }

    /// The main queue drains before the display frame.
    func tick() {
        runTurns()
        runFrameOnly()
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
        // A second bind replaces the first, as in UIBuilder.
        bindings.last?.unbind()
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
    @Published var showsFirst = true
    @Published var showsSecond = false
}

/// Two rendered declarations of `rating:hero` with payloads "A" and "B"; with `secondId` the second
/// one is another element, shown from the start.
@MainActor
private final class TwoNodeFlow {
    let model = TwoNodeModel()
    private var window: UIWindow!

    init(resolver: any AdaptyUICustomElementsResolver, secondId: String? = nil) throws {
        model.showsSecond = secondId != nil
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
            screen: fixture.screen,
            secondId: secondId ?? "hero"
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
    let secondId: String

    private func element(_ payload: String, id: String = "hero") -> AdaptyUICustomElementView {
        .init(VC.CustomElement(id: id, type: "rating", assets: nil, strings: nil, bindings: nil, payload: payload, fallback: nil))
    }

    var body: some View {
        VStack {
            if model.showsFirst { element("A") }
            if model.showsSecond { element("B", id: secondId) }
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
    /// Every list given to `onChanged`.
    let log = EmitLog()

    /// `nil` omits the argument: the default counters of the registry.
    init(counters: SlotCounters? = SlotCounters()) throws {
        let frames = FakeFrames()
        self.frames = frames
        fixture = try SessionContextFixture()
        sessions = if let counters {
            HostedElementSessions(scheduler: frames, counters: counters)
        } else {
            HostedElementSessions(scheduler: frames)
        }
        sessions.onChanged = log.record
    }

    /// View "v" with one open session, its frame gone and nothing sent.
    static func opened(sourceLocation: SourceLocation = #_sourceLocation) throws -> (Harness, HostedElementSession) {
        let harness = try Harness()
        let session = try harness.open("v")
        harness.frames.tick()
        #expect(harness.log.sets.isEmpty, sourceLocation: sourceLocation)
        return (harness, session)
    }

    /// The listener attaches and offers slot "b" once, on the first list. The caller clears `onEmit`.
    func addOnFirstList(to session: HostedElementSession) -> Box<PluginSlotRenderer?> {
        let added = Box<PluginSlotRenderer?>(nil)
        log.onEmit = { _ in
            guard log.sets.count == 1 else { return }
            do {
                let (_, renderer) = try attach(session, id: "b")
                renderer.offer(Self.offer(token: 1))
                added.value = renderer
            } catch {
                Issue.record(error)
            }
        }
        return added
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
