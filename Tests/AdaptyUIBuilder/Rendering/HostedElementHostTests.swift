//
//  HostedElementHostTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@testable import AdaptyUIBuilder
import SwiftUI
import Testing
import UIKit

/// Host of a hosted custom element: one renderer per attach that outlives transient view
/// lifetime, the binding lease, sends, and the host width input of the flow root.
@Suite("Hosted custom element host", .serialized)
@MainActor
struct HostedElementHostTests {
    @Test("attached comes first with the live context, then updates on change only")
    func attachOrderAttachedThenUpdates() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }
            #expect(harness.renderer.events == ["attached:1"])
            #expect(harness.renderer.enabled == [true])

            try harness.setBound(2)
            try await harness.waitUntil { harness.renderer.events.count == 2 }
            #expect(harness.renderer.events == ["attached:1", "update:2"])

            // The host width is not part of the context projection.
            harness.model.hostWidth = 280
            try await harness.waitUntil { harness.attachment.hostWidth == 280 }
            #expect(harness.renderer.events == ["attached:1", "update:2"])

            harness.model.isEnabled = false
            try await harness.waitUntil { harness.renderer.events.count == 3 }
            #expect(harness.renderer.events == ["attached:1", "update:2", "update:2"])
            #expect(harness.renderer.enabled == [true, true, false])
            #expect(harness.factoryInvocations == 1)
        }
    }

    @Test("the container gate takes input only while the element is enabled and the slot has width; drawing stays")
    func containerGateFollowsEnabled() {
        let container = AdaptyUIHostedElementContainerView()
        container.frame = CGRect(x: 0, y: 0, width: 100, height: 40)
        let field = UITextField()
        container.addSubview(field)
        container.isContentShown = true
        #expect(container.isGateOpen && container.isInputOpen)
        #expect(container.isUserInteractionEnabled && !container.accessibilityElementsHidden)

        container.isEnabled = false
        #expect(container.isGateOpen, "a disabled element is still drawn")
        #expect(!container.isHidden)
        #expect(!container.isInputOpen)
        #expect(container.isUserInteractionEnabled, "kept hit-testable to swallow touches")
        #expect(container.hitTest(CGPoint(x: 10, y: 10), with: nil) === container)
        #expect(container.hitTest(CGPoint(x: 500, y: 10), with: nil) == nil)
        #expect(container.accessibilityElementsHidden)

        container.isEnabled = true
        #expect(container.isInputOpen && container.isUserInteractionEnabled && !container.accessibilityElementsHidden)

        // A collapsed slot (zero width) draws and exposes nothing.
        container.frame = CGRect(x: 0, y: 0, width: 0, height: 40)
        #expect(!container.isGateOpen && !container.isInputOpen && container.isHidden)
        #expect(container.accessibilityElementsHidden && !container.isUserInteractionEnabled)
        container.frame = CGRect(x: 0, y: 0, width: 100, height: 40)
        #expect(container.isGateOpen && container.isInputOpen && !container.isHidden)

        // Closed gate wins over enabled.
        container.isEnabled = false
        container.isEnabled = true
        container.isEnded = true
        #expect(!container.isGateOpen && !container.isInputOpen && container.isHidden)
    }

    @Test("the delivered context's enabled state reaches the container gate")
    func deliveredEnabledReachesTheGate() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }
            #expect(harness.attachment.container.isEnabled)
            harness.model.isEnabled = false
            try await harness.waitUntil { harness.renderer.enabled.last == false }
            #expect(!harness.attachment.container.isEnabled)
            harness.model.isEnabled = true
            try await harness.waitUntil { harness.renderer.enabled.last == true }
            #expect(harness.attachment.container.isEnabled)
        }
    }

    @Test("A temporary window detach and a view re-creation keep the renderer")
    func factoryRunsOncePerAttach() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }
            let host = harness.attachment.container
            let child = UIView()
            _ = try harness.bind(child)

            // Temporary window detach.
            let rootView = try #require(harness.controller.view)
            rootView.removeFromSuperview()
            await harness.settle()
            #expect(host.window == nil)
            harness.window.addSubview(rootView)
            await harness.settle()
            #expect(host.window != nil)

            // SwiftUI re-creates the element view under a new identity: the host is adopted again.
            harness.model.identity += 1
            await harness.settle()
            // The same element moved to another branch of the tree.
            harness.model.alternate = true
            await harness.settle()

            #expect(harness.factoryInvocations == 1)
            #expect(harness.renderer.events == ["attached:1"])
            #expect(harness.attachment.container === host)
            #expect(host.superview != nil)
            #expect(host.window != nil)
            #expect(child.superview === host)
        }
    }

    @Test("An occurrence that leaves the rendered configuration disposes once")
    func removedOccurrenceDisposesOnce() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }
            let first = harness.attachment

            harness.model.shown = false
            try await harness.waitUntil { harness.renderer.events.last == "disposed" }
            await harness.settle()
            #expect(harness.renderer.events == ["attached:1", "disposed"])
            #expect(first.isDisposed)
            #expect(first.bind(child: UIView()) == nil)

            // Coming back is a new attach.
            harness.model.shown = true
            try await harness.waitUntil { harness.renderers.count == 2 }
            #expect(harness.renderers[0].events == ["attached:1", "disposed"])
            #expect(harness.renderers[1].events == ["attached:1"])
            #expect(harness.attachment !== first)
        }
    }

    @Test("A view dismantled before its replacement is made keeps the attachment")
    func dismantleBeforeMakeKeepsAttachment() async throws {
        let fixture = try Fixture()
        let probe = FactoryProbe()
        let registry = AdaptyUIHostedElementRegistry()
        let attach = {
            registry.attach(fixture.occurrence, factory: probe.factory, context: fixture.context(), hostWidth: nil)
        }
        let attachment = attach()
        let first = AdaptyUIHostedElementFrameView()
        attachment.show(in: first)

        // Dismantled first, made again within the same main-queue turn.
        first.dismantle()
        #expect(attachment.container.superview == nil)
        let again = attach()
        #expect(again === attachment)
        let second = AdaptyUIHostedElementFrameView()
        again.show(in: second)
        // Past the deferred check.
        try await Task.sleep(for: .milliseconds(50))
        #expect(probe.renderers.single?.events == ["attached:1"])
        #expect(attachment.container.superview === second)

        // Dismantled with no replacement: the occurrence is gone.
        second.dismantle()
        try await pollUntil { attachment.isDisposed }
        #expect(probe.renderers.single?.events == ["attached:1", "disposed"])
        #expect(attach() !== attachment)
        #expect(probe.renderers.count == 2)
    }

    @Test("Another live node of the occurrence waits with its fallback and takes over when the owner leaves")
    func duplicateOccurrenceWaitsAndRecovers() async throws {
        let fixture = try Fixture()
        let probe = FactoryProbe()
        let registry = AdaptyUIHostedElementRegistry()
        let attach = {
            registry.attach(fixture.occurrence, factory: probe.factory, context: fixture.context(), hostWidth: nil)
        }
        func show(_ frame: AdaptyUIHostedElementFrameView, _ slot: AdaptyUIHostedSlotSizing) {
            attach().show(in: frame, sizing: slot)
        }
        let (a, b, c) = (AdaptyUIHostedElementFrameView(), AdaptyUIHostedElementFrameView(), AdaptyUIHostedElementFrameView())
        let (sa, sb, sc) = (AdaptyUIHostedSlotSizing(), AdaptyUIHostedSlotSizing(), AdaptyUIHostedSlotSizing())
        show(a, sa)
        let attachment = attach()

        // Three live nodes: the first keeps the slot, the rest are contested one turn later.
        show(b, sb)
        show(c, sc)
        await mainQueueTurn()
        #expect(attachment.container.superview === a)
        #expect(sa.attachment === attachment && !sa.isContested)
        #expect(sb.isContested && sc.isContested)
        #expect(sb.attachment == nil && sc.attachment == nil)
        #expect(probe.renderers.single?.events == ["attached:1"])

        // The owner leaves: the earliest waiter takes over, the attachment is not ended.
        a.dismantle()
        try await Task.sleep(for: .milliseconds(50))
        #expect(!attachment.isDisposed)
        #expect(attachment.container.superview === b)
        #expect(sb.attachment === attachment && !sb.isContested)
        #expect(sc.isContested)

        // A waiting node that leaves is forgotten; the last owner leaving ends the occurrence.
        c.dismantle()
        b.dismantle()
        try await pollUntil { attachment.isDisposed }
        #expect(probe.renderers.single?.events == ["attached:1", "disposed"])
    }

    @Test("A view made before the one it replaces is dismantled gets the slot in the same turn")
    func makeBeforeDismantleKeepsAttachment() async throws {
        let fixture = try Fixture()
        let probe = FactoryProbe()
        let registry = AdaptyUIHostedElementRegistry()
        let (old, new) = (AdaptyUIHostedElementFrameView(), AdaptyUIHostedElementFrameView())
        let (oldSlot, newSlot) = (AdaptyUIHostedSlotSizing(), AdaptyUIHostedSlotSizing())
        for (frame, slot) in [(old, oldSlot), (new, newSlot)] {
            let attachment = registry.attach(fixture.occurrence, factory: probe.factory, context: fixture.context(), hostWidth: nil)
            attachment.show(in: frame, sizing: slot)
        }
        let attachment = try #require(registry.peek(fixture.occurrence))
        old.dismantle()
        #expect(attachment.container.superview === new)
        #expect(newSlot.attachment === attachment && attachment.sizing === newSlot)
        // It was never a duplicate: no fallback, now or later.
        #expect(!newSlot.isContested)
        await mainQueueTurn()
        #expect(!newSlot.isContested && !attachment.isEnded)
        #expect(probe.renderers.single?.events == ["attached:1"])
    }

    @Test("An outgoing view of a removal transition does not keep the attachment from the incoming one")
    func outgoingViewYieldsToIncoming() async throws {
        let fixture = try Fixture()
        let probe = FactoryProbe()
        let registry = AdaptyUIHostedElementRegistry()
        let attachment = registry.attach(fixture.occurrence, factory: probe.factory, context: fixture.context(), hostWidth: nil)
        let outgoing = AdaptyUIHostedElementFrameView()
        let outgoingSlot = AdaptyUIHostedSlotSizing()
        let tracker = HostedSlotNodesTracker()
        attachment.show(in: outgoing, sizing: outgoingSlot)
        tracker.update([HostedSlotNode(outgoingSlot)])

        // The incoming node is made while the outgoing one is still alive but no longer listed.
        let incoming = AdaptyUIHostedElementFrameView()
        let incomingSlot = AdaptyUIHostedSlotSizing()
        attachment.show(in: incoming, sizing: incomingSlot)
        #expect(attachment.container.superview === outgoing)
        tracker.update([HostedSlotNode(incomingSlot)])
        #expect(attachment.container.superview === incoming)
        #expect(outgoingSlot.isContested && !incomingSlot.isContested)

        // The removal transition ends one turn later.
        try await Task.sleep(for: .milliseconds(50))
        outgoing.dismantle()
        try await Task.sleep(for: .milliseconds(50))
        #expect(!attachment.isDisposed)
        #expect(attachment.container.superview === incoming)
        #expect(!incomingSlot.isContested)
        #expect(incomingSlot.attachment === attachment)
        #expect(probe.renderers.single?.events == ["attached:1"])
    }

    @Test("An animated switch between two branches with the same occurrence shows the ready content on the incoming node", arguments: SlotContainer.allCases)
    func animatedBranchSwitchKeepsTheIncomingNode(container: SlotContainer) async throws {
        let nodes = try SlotNodes(["A"], container: container)
        let child = try await nodes.makeReady()
        let attachment = nodes.attachment
        let outgoing = try #require(attachment.container.superview)

        try await nodes.change(to: ["B"], animated: true)
        // From the first turn on, while the outgoing node is still alive.
        #expect(outgoing.window != nil)
        #expect(attachment.container.superview !== outgoing)
        #expect(attachment.container.window != nil && attachment.container.isGateOpen)
        #expect(!nodes.fallbacks.contains("B"))
        #expect(nodes.renderer.ids == ["A", "B"])

        // Back during the transition: the first one is the incoming node now.
        try await Task.sleep(for: .milliseconds(100))
        try await nodes.change(to: ["A"], animated: true)
        #expect(attachment.container.window != nil && attachment.container.isGateOpen)
        #expect(!nodes.fallbacks.contains("A"))

        // The removal transition is over: still one renderer, still shown, never ended.
        try await Task.sleep(for: .milliseconds(600))
        await nodes.settle()
        #expect(nodes.fallbacks.isEmpty)
        #expect(nodes.renderer.ids == ["A", "B", "A"])
        #expect(nodes.probe.renderers.count == 1 && !attachment.isEnded)
        #expect(child.superview === attachment.container && child.window != nil && attachment.container.isGateOpen)
    }

    @Test("An animated section of a flow that switches between branches with the same element keeps the content", arguments: [true, false])
    func sectionSwitchKeepsTheContent(animated: Bool) async throws {
        let flow = try SectionFlow(animated: animated)
        try await flow.waitUntil { flow.probe.renderers.count == 1 && flow.probe.renderers[0].offers.first != nil }
        let attachment = flow.probe.renderers[0].attachment
        let child = UIView()
        let binding = try #require(attachment.bind(child: child))
        binding.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 1)
        try await flow.waitUntil { attachment.container.isGateOpen }
        let outgoing = try #require(attachment.container.superview)

        for index in [1, 0] {
            let drawn = CommittedFrames { attachment.container.window != nil && attachment.container.isGateOpen }
            defer { drawn.stop() }
            try flow.select(index)
            // No forced layout: the frames are SwiftUI's own.
            try await pollUntil { flow.probe.renderers[0].ids.last == (index == 0 ? "zero" : "one") }
            if index == 1, animated {
                #expect(outgoing.window != nil, "the outgoing branch is still in its transition")
            }
            try await drawn.wait(frames: 10)
            // iOS 18 may lay the new view out one display frame later.
            #expect(drawn.frames.filter { !$0 }.count <= 1)
            #expect(drawn.frames.last == true)
            #expect(child.superview === attachment.container)
            try await Task.sleep(for: .milliseconds(700))
        }
        #expect(flow.probe.renderers.count == 1)
        // Every state change is an update of its own.
        let ids = flow.probe.renderers[0].ids
        #expect(zip([""] + ids, ids).filter { $0 != $1 }.map(\.1) == ["zero", "one", "zero"])
        #expect(!attachment.isEnded)
    }

    // MARK: Two live nodes: the first one draws

    @Test("A second node that appears leaves a ready first one alone and shows its fallback", arguments: [false, true])
    func secondNodeLeavesTheReadyFirstAlone(animated: Bool) async throws {
        let nodes = try SlotNodes(["A"])
        let child = try await nodes.makeReady()
        let attachment = nodes.attachment
        let owner = attachment.container.superview

        try await nodes.change(to: ["A", "B"], animated: animated)
        for _ in 0 ..< 10 {
            #expect(attachment.container.superview === owner && attachment.container.isGateOpen)
            #expect(!nodes.fallbacks.contains("A"))
            await nodes.settle(turns: 1)
        }
        #expect(nodes.fallbacks == ["B"])
        #expect(child.superview === attachment.container)
        #expect(attachment.frame == CGSize(width: 80, height: 40) && owner?.bounds.size == CGSize(width: 80, height: 40))
        #expect(nodes.probe.renderers.count == 1 && nodes.attachment === attachment)
        #expect(nodes.renderer.events == ["attached:1"] && nodes.renderer.ids == ["A"])
        #expect(nodes.renderer.offers.count == 1)

        // The second leaves: nothing changes for the first.
        try await nodes.change(to: ["A"], animated: animated)
        try await Task.sleep(for: .milliseconds(400))
        await nodes.settle()
        #expect(nodes.fallbacks.isEmpty)
        #expect(attachment.container.superview === owner && attachment.container.isGateOpen && !attachment.isEnded)
        #expect(nodes.renderer.events == ["attached:1"] && nodes.renderer.offers.count == 1)
    }

    @Test("A second node that appears before the first usable frame waits; the first one becomes ready")
    func secondNodeWaitsBeforeTheFirstFrame() async throws {
        let nodes = try SlotNodes(["A"])
        try await pollUntil { nodes.probe.renderers.count == 1 }
        let owner = nodes.attachment.container.superview

        try await nodes.change(to: ["A", "B"])
        await nodes.settle()
        #expect(nodes.fallbacks == ["A", "B"])
        #expect(nodes.attachment.container.superview === owner)
        #expect(nodes.renderer.ids == ["A"])

        _ = try await nodes.makeReady()
        await nodes.settle()
        #expect(nodes.fallbacks == ["B"])
        #expect(nodes.attachment.container.superview === owner)
        #expect(nodes.probe.renderers.count == 1 && nodes.renderer.ids == ["A"])
    }

    @Test("The first node leaves: the second gets the same slot in that pass and its context one turn later")
    func secondNodeTakesOverWhenTheFirstLeaves() async throws {
        let nodes = try SlotNodes(["A"])
        let child = try await nodes.makeReady()
        let attachment = nodes.attachment
        try await nodes.change(to: ["A", "B"])
        await nodes.settle()
        try #require(nodes.fallbacks == ["B"])

        nodes.model.nodes = ["B"]
        nodes.layout()
        #expect(attachment.container.window != nil && attachment.container.isGateOpen)
        await nodes.settle(turns: 1)
        #expect(nodes.renderer.ids == ["A", "B"])
        #expect(nodes.fallbacks.isEmpty)
        #expect(child.superview === attachment.container && child.window != nil)
        #expect(nodes.probe.renderers.count == 1 && !attachment.isEnded)
        await nodes.settle()
        #expect(attachment.container.superview?.bounds.size == CGSize(width: 80, height: 40))
    }

    @Test("Three nodes: the order of appearance decides", arguments: [
        (["B", "C"], "B", ["C"]),
        (["A", "C"], "A", ["C"]),
        (["C"], "C", []),
    ])
    func threeNodesFollowTheOrderOfAppearance(left: [String], owner: String, fallbacks: [String]) async throws {
        let nodes = try SlotNodes(["A"])
        _ = try await nodes.makeReady()
        // C is above B in the layout, but it comes later.
        try await nodes.change(to: ["A", "B"])
        try await nodes.change(to: ["C", "A", "B"])
        await nodes.settle()
        #expect(nodes.fallbacks == ["B", "C"] && nodes.renderer.ids == ["A"])

        try await nodes.change(to: left)
        await nodes.settle()
        #expect(nodes.renderer.ids.last == owner)
        #expect(nodes.fallbacks == fallbacks)
        #expect(nodes.probe.renderers.count == 1 && !nodes.attachment.isEnded)
    }

    @Test("A new view of the same element replaces the old one without a fallback frame")
    func replacementShowsNoFallback() async throws {
        let nodes = try SlotNodes(["A"])
        let child = try await nodes.makeReady()
        let attachment = nodes.attachment
        let old = attachment.container.superview
        let made = nodes.model.fallbacksMade

        nodes.model.nodes = ["A#2"]
        nodes.layout()
        #expect(attachment.container.superview !== old && attachment.container.window != nil)
        // The new view is laid out for the slot one turn later.
        for _ in 0 ..< 10 {
            await nodes.settle(turns: 1)
            #expect(attachment.container.window != nil && attachment.container.isGateOpen)
            #expect(attachment.container.superview?.bounds.size == CGSize(width: 80, height: 40))
        }
        #expect(nodes.model.fallbacksMade == made)
        #expect(child.superview === attachment.container)
        #expect(nodes.probe.renderers.count == 1 && nodes.renderer.events == ["attached:1"])
    }

    @Test("A surrender with two nodes shows both fallbacks")
    func surrenderShowsBothFallbacks() async throws {
        let nodes = try SlotNodes(["A"])
        _ = try await nodes.makeReady()
        try await nodes.change(to: ["A", "B"])
        await nodes.settle()
        try #require(nodes.fallbacks == ["B"])
        nodes.attachment.surrender()
        await nodes.settle()
        #expect(nodes.fallbacks == ["A", "B"])
        #expect(nodes.registry.isSurrendered(nodes.fixture.occurrence))
        #expect(nodes.renderer.events == ["attached:1", "disposed"])
    }

    @Test("A real duplicate in a hosting controller keeps one owner across parent updates")
    func duplicateSurvivesParentUpdates() async throws {
        let fixture = try Fixture()
        let probe = FactoryProbe()
        let registry = AdaptyUIHostedElementRegistry()
        let context = fixture.context()
        let model = HarnessModel()
        let root = TwoSlots(model: model) { width in
            AdaptyUIHostedElementSlot(
                registry: registry,
                occurrence: fixture.occurrence,
                factory: probe.factory,
                context: context,
                hostWidth: width,
                fallback: AnyView(Color.red.frame(height: 20))
            )
        }
        let window = render(root)
        try await pollUntil { probe.renderers.count == 1 }
        let attachment = try #require(registry.peek(fixture.occurrence))
        try await pollUntil { attachment.sizing?.isContested == false && attachment.container.superview != nil }
        let owner = attachment.sizing
        for width in [300, 280, 260, 240] {
            model.hostWidth = CGFloat(width)
            try await Task.sleep(for: .milliseconds(100))
            window.rootViewController?.view.layoutIfNeeded()
        }
        #expect(probe.renderers.count == 1)
        #expect(!attachment.isDisposed)
        #expect(attachment.sizing === owner, "no ping-pong between the two nodes")
        #expect(owner?.isContested == false)
        withExtendedLifetime(window) {}
    }

    @Test("Two hosted elements taking one position in turn never share an attachment")
    func alternatingElementsAtOnePositionKeepOwnAttachments() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }
            let hero = harness.renderers[0]
            #expect(hero.ids == ["hero"])

            // Another custom_id at the same structural position.
            harness.model.second = true
            try await harness.waitUntil { harness.renderers.count == 2 && hero.events.last == "disposed" }
            let side = harness.renderers[1]
            #expect(side.ids == ["side"])
            #expect(side.events == ["attached:1"])
            #expect(hero.events == ["attached:1", "disposed"])
            #expect(hero.ids == ["hero"])
            #expect(harness.attachment.container.window != nil)

            // Back to the first element: a new attach, the second one ends once.
            harness.model.second = false
            try await harness.waitUntil { harness.renderers.count == 3 && side.events.last == "disposed" }
            #expect(side.events == ["attached:1", "disposed"])
            #expect(side.ids == ["side"])
            #expect(harness.renderers[2].ids == ["hero"])

            // A new screen instance at the same position is a new occurrence too.
            harness.model.otherScreen = true
            try await harness.waitUntil { harness.renderers.count == 4 && harness.renderers[2].events.last == "disposed" }
            #expect(harness.renderers[2].events == ["attached:1", "disposed"])
            #expect(harness.renderers[3].events == ["attached:1"])
            #expect(harness.renderers.allSatisfy { $0.events.filter { $0 == "disposed" }.count <= 1 })
        }
    }

    @Test("Deallocating the owning view model disposes once")
    func ownerDeallocationDisposesOnce() throws {
        let fixture = try Fixture()
        let probe = FactoryProbe()
        weak var weakViewModel: AdaptyUICustomElementsViewModel?
        do {
            let viewModel = AdaptyUICustomElementsViewModel(customElementsResolver: nil)
            weakViewModel = viewModel
            _ = viewModel.hostedElements.attach(
                fixture.occurrence,
                factory: probe.factory,
                context: fixture.context(),
                hostWidth: nil
            )
            #expect(probe.renderers.single?.events == ["attached:1"])
        }
        #expect(weakViewModel == nil)
        #expect(probe.renderers.single?.events == ["attached:1", "disposed"])
    }

    @Test("A binding update keeps the mount, the lease and the frame")
    func bindingUpdateKeepsMount() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }
            let child = UIView()
            let binding = try harness.bind(child)
            binding.submitMeasuredSize(CGSize(width: 120, height: 40), forOffer: 0)

            try harness.setBound(4)
            try await harness.waitUntil { harness.renderer.events.count == 2 }

            #expect(harness.factoryInvocations == 1)
            #expect(harness.renderer.events == ["attached:1", "update:4"])
            #expect(binding.isBound)
            #expect(child.superview === harness.attachment.container)
            #expect(harness.attachment.frame == CGSize(width: 120, height: 40))
            // The lease is still live.
            binding.submitMeasuredSize(CGSize(width: 120, height: 48), forOffer: 0)
            #expect(harness.attachment.frame == CGSize(width: 120, height: 48))
        }
    }

    @Test("A replaced or disposed child is removed only while still in the slot")
    func replacedChildIsRemovedOnlyIfStillParented() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }
            let attachment = harness.attachment
            let container = attachment.container
            let elsewhere = UIView()

            // Still in the slot: removed on replacement, the old lease is revoked.
            let a = UIView()
            let leaseA = try harness.bind(a)
            let b = UIView()
            let leaseB = try harness.bind(b)
            #expect(a.superview == nil)
            #expect(b.superview === container)
            leaseA.submitMeasuredSize(CGSize(width: 10, height: 10), forOffer: 0)
            leaseA.unbind()
            #expect(attachment.frame == nil)
            #expect(b.superview === container)
            leaseB.submitMeasuredSize(CGSize(width: 30, height: 20), forOffer: 0)
            #expect(attachment.frame == CGSize(width: 30, height: 20))

            // Moved elsewhere meanwhile: the new parent keeps it.
            elsewhere.addSubview(b)
            let c = UIView()
            _ = try harness.bind(c)
            #expect(b.superview === elsewhere)

            // The same on disposal.
            harness.model.shown = false
            try await harness.waitUntil { attachment.isDisposed }
            #expect(c.superview == nil)
            #expect(b.superview === elsewhere)
            #expect(attachment.bind(child: UIView()) == nil)
        }
    }

    @Test("A new child or a new attach starts without the old geometry")
    func reattachClearsGeometry() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }

            let leaseA = try harness.bind(UIView())
            leaseA.submitMeasuredSize(CGSize(width: 120, height: 40), forOffer: 0)
            try await harness.waitUntil { harness.slotSize == CGSize(width: 120, height: 40) }

            // A new child starts without the old frame (0 × 1); the revoked lease cannot bring it back.
            let leaseB = try harness.bind(UIView())
            #expect(harness.attachment.frame == nil)
            try await harness.waitUntil { harness.slotSize == CGSize(width: 0, height: 1) }
            leaseA.submitMeasuredSize(CGSize(width: 200, height: 80), forOffer: 0)
            await harness.settle()
            #expect(harness.attachment.frame == nil)
            #expect(harness.slotSize == CGSize(width: 0, height: 1))
            leaseB.submitMeasuredSize(CGSize(width: 90, height: 30), forOffer: 0)
            try await harness.waitUntil { harness.slotSize == CGSize(width: 90, height: 30) }

            // A new attach starts empty as well.
            harness.model.shown = false
            await harness.settle()
            harness.model.shown = true
            try await harness.waitUntil { harness.renderers.count == 2 }
            await harness.settle()
            #expect(harness.attachment.frame == nil)
            #expect(harness.slotSize == CGSize(width: 0, height: 1))
        }
    }

    @Test("The host width published by the flow root reaches the host")
    func hostWidthReachesHost() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }
            #expect(harness.attachment.hostWidth == 320)

            harness.model.hostWidth = 240
            try await harness.waitUntil { harness.attachment.hostWidth == 240 }

            // Without a flow root the width is unknown.
            harness.model.hostWidth = nil
            try await harness.waitUntil { harness.attachment.hostWidth == nil }
            #expect(harness.renderer.events == ["attached:1"])

            // The flow root publishes the width of the flow view: the safe area is added back
            // unless the safe area is overridden, in which case the proxy is the whole view.
            #expect(AdaptyUIPaywallView_Internal.hostWidth(
                proxyWidth: 300,
                safeArea: EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 12),
                safeAreaOverridden: false
            ) == 322)
            #expect(AdaptyUIPaywallView_Internal.hostWidth(
                proxyWidth: 300,
                safeArea: EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 12),
                safeAreaOverridden: true
            ) == 300)
        }
    }

    // MARK: Binding

    @Test("bind inserts the child into the slot; a child with another parent is moved")
    func bindInsertsTheChild() throws {
        let slot = try BareSlot()
        let elsewhere = UIView()
        let child = UIView()
        elsewhere.addSubview(child)

        let binding = try #require(slot.attachment.bind(child: child))
        #expect(child.superview === slot.attachment.container)
        #expect(elsewhere.subviews.isEmpty)
        #expect(binding.isBound)

        // A view that holds the slot cannot go into it.
        #expect(slot.attachment.bind(child: slot.attachment.container) == nil)
        #expect(binding.isBound)
    }

    @Test("unbind removes only its own child")
    func unbindRemovesOnlyItsOwnChild() throws {
        let slot = try BareSlot()
        let child = UIView()
        let binding = try #require(slot.attachment.bind(child: child))
        binding.unbind()
        #expect(child.superview == nil && !binding.isBound)

        let moved = UIView()
        let elsewhere = UIView()
        let second = try #require(slot.attachment.bind(child: moved))
        elsewhere.addSubview(moved)
        #expect(!second.isBound)
        second.unbind()
        #expect(moved.superview === elsewhere && !second.isBound)
    }

    @Test("a replaced binding is not bound and changes nothing")
    func replacedBindingIsNotBound() throws {
        let slot = try BareSlot()
        let container = slot.attachment.container
        let a = UIView(), b = UIView()
        let first = try #require(slot.attachment.bind(child: a))
        let second = try #require(slot.attachment.bind(child: b))
        #expect(!first.isBound && second.isBound && a.superview == nil)
        first.submitMeasuredSize(CGSize(width: 10, height: 10), forOffer: 0)
        #expect(slot.attachment.frame == nil)
        first.unbind()
        #expect(b.superview === container && second.isBound)

        // The same child again stays in the slot.
        let third = try #require(slot.attachment.bind(child: b))
        #expect(!second.isBound && third.isBound)
        second.unbind()
        #expect(b.superview === container)
    }

    @Test("a late size of a revoked binding does not resize the same child")
    func lateSizeOfARevokedBindingDoesNotResizeTheSameChild() throws {
        let slot = try BareSlot()
        let attachment: HostedSlotAttachment = slot.attachment
        let child = UIView()
        let first = try #require(attachment.bind(child: child))
        let second = try #require(attachment.bind(child: child))
        attachment.hostWidth = 320
        attachment.sizingModel.select(width: 200)
        attachment.sizingModel.flush()
        // Every binding numbers its samples from 1: only a sample that nothing has overtaken yet, or
        // one with a higher number, would be applied if the first binding still worked.
        first.submitMeasuredSize(CGSize(width: 90, height: 50), forOffer: 1)
        #expect(attachment.frame == nil)
        second.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 1)
        #expect(attachment.frame == CGSize(width: 80, height: 40))
        first.submitMeasuredSize(CGSize(width: 90, height: 50), forOffer: 1)
        #expect(attachment.frame == CGSize(width: 80, height: 40))
        second.submitMeasuredSize(CGSize(width: 90, height: 50), forOffer: 1)
        #expect(attachment.frame == CGSize(width: 90, height: 50))
    }

    @Test("a child that ends the attachment while being inserted is not bound")
    func childEndingTheAttachmentOnInsertionIsNotBound() throws {
        let slot = try BareSlot()
        let attachment: HostedSlotAttachment = slot.attachment
        let child = ReentrantView()
        child.onInsert = { attachment.retire() }

        #expect(attachment.bind(child: child) == nil)
        #expect(child.superview == nil && attachment.container.subviews.isEmpty)
    }

    @Test("an old child whose removal ends the attachment leaves nothing bound")
    func oldChildEndingTheAttachmentOnRemoval() throws {
        let slot = try BareSlot()
        let attachment: HostedSlotAttachment = slot.attachment
        let old = ReentrantView()
        let first = try #require(attachment.bind(child: old))
        old.onRemove = { attachment.retire() }

        let child = UIView()
        let second = attachment.bind(child: child)
        #expect(second == nil && !first.isBound)
        #expect(child.superview == nil && attachment.container.subviews.isEmpty)
    }

    @Test("an old child whose removal binds another child keeps that binding only")
    func oldChildBindingAnotherOnRemoval() throws {
        let slot = try BareSlot()
        let attachment: HostedSlotAttachment = slot.attachment
        let old = ReentrantView()
        let first = try #require(attachment.bind(child: old))
        let other = UIView()
        var inner: (any AdaptySlotBinding)?
        old.onRemove = { inner = attachment.bind(child: other) }

        let child = UIView()
        let outer = attachment.bind(child: child)
        #expect(outer == nil && !first.isBound)
        #expect(inner?.isBound == true)
        #expect(attachment.container.subviews == [other])

        // The surviving binding is the current one.
        inner?.unbind()
        #expect(attachment.container.subviews.isEmpty)
    }

    @Test("a child that stores its own binding is released after unbind and after the slot ends", arguments: [false, true])
    func revokedBindingDropsItsChild(endsSlot: Bool) async throws {
        let slot = try BareSlot()
        weak var released: SelfBindingView?
        try autoreleasepool {
            let view = SelfBindingView()
            view.binding = try #require(slot.attachment.bind(child: view))
            released = view
            if endsSlot {
                slot.attachment.retire()
            } else {
                view.binding?.unbind()
            }
        }
        await mainQueueTurn()
        #expect(released == nil)
    }

    @Test("a child that binds another one while it is unbound keeps the replacement's size")
    func reentrantBindOnUnbindKeepsItsSize() throws {
        let slot = try BareSlot()
        let attachment: HostedSlotAttachment = slot.attachment
        let old = ReentrantView()
        let first = try #require(attachment.bind(child: old))
        let other = UIView()
        var inner: (any AdaptySlotBinding)?
        old.onRemove = {
            inner = attachment.bind(child: other)
            inner?.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
        }

        first.unbind()
        #expect(inner?.isBound == true)
        #expect(attachment.frame == CGSize(width: 80, height: 40))
    }

    @Test("a child moved out of the slot changes neither the frame nor the applied token")
    func movedChildCannotSubmitASize() throws {
        let slot = try BareSlot()
        let attachment: HostedSlotAttachment = slot.attachment
        let child = UIView()
        let binding = try #require(attachment.bind(child: child))
        attachment.hostWidth = 320
        for width in [200.0, 100.0] {
            attachment.sizingModel.select(width: width)
            attachment.sizingModel.flush()
        }
        #expect(attachment.sizingModel.currentOffer?.token == 2)
        binding.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 1)

        let elsewhere = UIView()
        elsewhere.addSubview(child)
        binding.submitMeasuredSize(CGSize(width: 90, height: 50), forOffer: 2)
        #expect(attachment.frame == CGSize(width: 80, height: 40))
        #expect(attachment.sizingModel.appliedToken == 1)
    }

    @Test("elements of two navigators with one screen instance id have their own slots and latches")
    func navigatorsKeepOwnSlots() async throws {
        let probe = FactoryProbe()
        let fixture = try Fixture(resolver: AdaptyUIHostedElements { _, _ in probe.factory })
        let window = render(TwoNavigators(fixture: fixture))
        try await pollUntil { probe.renderers.count == 2 }
        let first = try #require(probe.renderers[0].slot as? HostedSlotAttachment)
        let second = try #require(probe.renderers[1].slot as? HostedSlotAttachment)
        #expect(first !== second)
        #expect(first.occurrence != second.occurrence)

        first.surrender()
        await mainQueueTurn()
        window.rootViewController?.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
        let registry = fixture.configuration.customElementsViewModel.hostedElements
        #expect(registry.isSurrendered(first.occurrence))
        #expect(!registry.isSurrendered(second.occurrence))
        #expect(!second.isEnded)
        #expect(probe.renderers.count == 2)
        #expect(probe.renderers.map(\.events) == [["attached:1", "disposed"], ["attached:1"]])
        withExtendedLifetime(window) {}
    }

    @Test("a custom element in the content of two navigators has a slot per navigator, each with its own surrender")
    func navigatorContentKeepsASlotPerNavigator() async throws {
        let flow = try NavigatorFlow()
        flow.present("main-1", in: "default")
        flow.present("sheet-1", in: "sheet")
        try await flow.waitUntil { flow.renderers("inner").count == 2 }
        await flow.settle()
        try #require(flow.renderers("bar").count == 2)
        let root = try #require(flow.renderer("bar", of: "root"))
        let sheet = try #require(flow.renderer("bar", of: "sheet"))
        #expect(root.attachment !== sheet.attachment)
        #expect(root.attachment.occurrence != sheet.attachment.occurrence)
        #expect(root.attachment.isShown && sheet.attachment.isShown)

        root.attachment.surrender()
        try await flow.waitUntil { root.events == ["attached:nil", "disposed"] }
        await flow.settle()
        let registry = flow.configuration.customElementsViewModel.hostedElements
        #expect(registry.isSurrendered(root.attachment.occurrence))
        #expect(!registry.isSurrendered(sheet.attachment.occurrence))
        #expect(!sheet.attachment.isEnded && sheet.attachment.isShown)
        #expect(sheet.events == ["attached:nil"])
        #expect(flow.renderers("bar").count == 2)
    }

    @Test("an element of the navigator content keeps its slot when the screen changes; one inside a screen gets a new slot")
    func navigatorContentKeepsItsSlotAcrossScreens() async throws {
        let flow = try NavigatorFlow()
        flow.present("main-1", in: "default")
        try await flow.waitUntil { flow.renderers("bar").count == 1 && flow.renderers("inner").count == 1 }
        let bar = flow.renderers("bar")[0]
        let first = flow.renderers("inner")[0]

        flow.present("main-2", in: "default")
        try await flow.waitUntil { flow.renderers("inner").count == 2 && first.events.last == "disposed" }
        await flow.settle()
        let second = flow.renderers("inner")[1]
        #expect(flow.renderers("bar").count == 1)
        #expect(!bar.attachment.isEnded && bar.attachment.isShown)
        #expect(!second.attachment.isEnded && second.attachment.isShown)

        // The navigator's own content has no screen; inside a screen the identity is its instance.
        #expect(bar.attachment.occurrence == HostedElementOccurrence(screenInstanceId: nil, navigatorId: "default", customType: "rating", customId: "bar"))
        #expect(first.attachment.occurrence == HostedElementOccurrence(screenInstanceId: "main-1", navigatorId: "default", customType: "rating", customId: "inner"))
        #expect(second.attachment.occurrence == HostedElementOccurrence(screenInstanceId: "main-2", navigatorId: "default", customType: "rating", customId: "inner"))
        // The screen handed to the context does not change: none outside a screen, as in 4.8.0.
        #expect(Set(bar.screens) == [AdaptyUIScreenInstanceKey.defaultValue.id])
        #expect(Set(first.screens) == ["main-1"])
        #expect(Set(second.screens) == ["main-2"])
    }

    @Test("a screen whose instance id is `fake` and the navigator's own content have separate slots", arguments: ["root", "screen"])
    func screenNamedFakeKeepsItsOwnSlot(surrendered: String) async throws {
        let flow = try NavigatorFlow()
        flow.present("fake", in: "default", screen: "twin")
        try await flow.waitUntil { flow.renderers("bar").count >= 1 }
        await flow.settle()
        try #require(flow.renderers("bar").count == 2)
        let ended = try #require(flow.renderer("bar", of: surrendered))
        let other = try #require(flow.renderer("bar", of: surrendered == "root" ? "screen" : "root"))

        ended.attachment.surrender()
        try await flow.waitUntil { ended.events == ["attached:nil", "disposed"] }
        await flow.settle()
        let registry = flow.configuration.customElementsViewModel.hostedElements
        #expect(registry.isSurrendered(ended.attachment.occurrence))
        #expect(!registry.isSurrendered(other.attachment.occurrence))
        #expect(!other.attachment.isEnded && other.attachment.isShown)
        #expect(flow.renderers("bar").count == 2)
    }

    @Test("a screen `fake` entered after the navigator's own element surrendered is hosted")
    func screenNamedFakeEnteredAfterASurrender() async throws {
        let flow = try NavigatorFlow()
        flow.present("main-1", in: "default")
        try await flow.waitUntil { flow.renderers("bar").count == 1 }
        let root = flow.renderers("bar")[0]
        root.attachment.surrender()
        try await flow.waitUntil { root.events == ["attached:nil", "disposed"] }

        flow.present("fake", in: "default", screen: "twin")
        await flow.settle()
        let inner = try #require(flow.renderer("bar", of: "screen"))
        #expect(!inner.attachment.isEnded && inner.attachment.isShown)
        #expect(flow.renderers("bar").count == 2)
    }

    // MARK: Retire

    @Test("retire ends at once; one turn later the renderer is disposed and the registry entry is gone")
    func retireDisposesAndLeavesTheRegistry() async throws {
        let slot = try BareSlot()
        let child = UIView()
        let binding = try #require(slot.attachment.bind(child: child))

        slot.attachment.retire()
        #expect(child.superview == nil && !binding.isBound)
        #expect(slot.renderers.single?.events == ["attached:1"])
        #expect(slot.peek === slot.attachment)

        await mainQueueTurn()
        #expect(slot.renderers.single?.events == ["attached:1", "disposed"])
        #expect(slot.peek == nil)

        slot.attachment.retire()
        await mainQueueTurn()
        #expect(slot.renderers.single?.events == ["attached:1", "disposed"])
    }

    @Test("retire does not end a newer attachment of the occurrence")
    func retireDoesNotEndANewerAttachment() async throws {
        let slot = try BareSlot()
        slot.attachment.retire()
        let newer = slot.attach()
        #expect(newer !== slot.attachment)

        await mainQueueTurn()
        #expect(slot.attachment.isDisposed && !newer.isEnded)
        #expect(slot.peek === newer)
        #expect(slot.renderers.map(\.events) == [["attached:1", "disposed"], ["attached:1"]])
    }

    // MARK: Send

    @Test("A send before the bind is dispatched at once")
    func sendBeforeBindIsDispatchedAtOnce() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }

        #expect(flow.attachment.send(["probe": "A"]))
        #expect(flow.receipts == ["hero:A"])
    }

    @Test("A disabled element's send is rejected, before and after the bind")
    func disabledSendIsRejected() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }
        try flow.setOwnEnabled(false)
        try await flow.waitUntil { flow.renderer.enabled.last == false }

        #expect(!flow.attachment.send(["probe": "1"]))
        _ = try flow.bind()
        #expect(!flow.attachment.send(["probe": "2"]))
        #expect(flow.receipts.isEmpty)

        try flow.setOwnEnabled(true)
        try await flow.waitUntil { flow.renderer.enabled.last == true }
        #expect(flow.attachment.send(["probe": "3"]))
        #expect(flow.receipts == ["hero:3"])
    }

    @Test("A disabled ancestor makes the context disabled and the send rejected")
    func disabledAncestorRejectsSend() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }
        _ = try flow.bind()
        try flow.setStackEnabled(false)
        try await flow.waitUntil { flow.renderer.enabled.last == false }
        #expect(flow.renderer.lastContext?.isEnabled == false)

        #expect(!flow.attachment.send(["probe": "1"]))
        #expect(flow.receipts.isEmpty)

        try flow.setStackEnabled(true)
        try await flow.waitUntil { flow.renderer.enabled.last == true }
        #expect(flow.attachment.send(["probe": "2"]))
        #expect(flow.receipts == ["hero:2"])
    }

    @Test("A send after retire or surrender is rejected", arguments: [false, true])
    func sendAfterEndIsRejected(surrender: Bool) async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }
        let attachment = flow.attachment
        _ = try flow.bind()

        if surrender { attachment.surrender() } else { attachment.retire() }
        #expect(!attachment.send(["probe": "1"]))
        #expect(flow.receipts.isEmpty)
    }

    @Test("A hand-off that throws is rejected")
    func dispatchFailureIsRejected() async throws {
        let flow = try SendFlow(dispatch: { context, payload in
            context.dispatchMessage(payload, handOff: { _ in throw HandOffFailure() })
        })
        try await flow.waitUntil { flow.renderers.count == 1 }

        #expect(!flow.attachment.send(["probe": "1"]))
        #expect(flow.receipts.isEmpty)
    }

    @Test("The public void sendMessage still dispatches directly: no enabled gate")
    func voidSendMessageUnchanged() async throws {
        let flow = try SendFlow()
        try await flow.waitUntil { flow.renderers.count == 1 }
        let context = try #require(flow.renderer.lastContext)

        context.sendMessage(["probe": "1"])
        #expect(flow.receipts == ["hero:1"])

        try flow.setOwnEnabled(false)
        try await flow.waitUntil { flow.renderer.enabled.last == false }
        let disabled = try #require(flow.renderer.lastContext)
        disabled.sendMessage(["probe": "2"])
        #expect(flow.receipts == ["hero:1", "hero:2"])

        // The result-returning form behind it.
        #expect(disabled.dispatchMessage(["probe": "3"]))
        #expect(flow.receipts == ["hero:1", "hero:2", "hero:3"])
    }
}

// MARK: - Harness

/// Lets everything already posted to the main queue run.
@MainActor
private func mainQueueTurn() async {
    await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
    }
}

/// Runs a one-shot action from inside its own insertion or removal.
private final class ReentrantView: UIView {
    var onInsert: (@MainActor () -> Void)?
    var onRemove: (@MainActor () -> Void)?

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        let action = superview == nil ? onRemove : onInsert
        if superview == nil { onRemove = nil } else { onInsert = nil }
        action?()
    }
}

/// A wrapper view that stores the binding of itself.
private final class SelfBindingView: UIView {
    var binding: (any AdaptySlotBinding)?
}

/// One attachment of a bare registry, without a window.
@MainActor
private final class BareSlot {
    private let fixture: Fixture
    private let probe = FactoryProbe()
    private let registry = AdaptyUIHostedElementRegistry()
    private(set) var attachment: HostedSlotAttachment!

    var renderers: [RecordingRenderer] { probe.renderers }
    var peek: HostedSlotAttachment? { registry.peek(fixture.occurrence) }

    init() throws {
        fixture = try Fixture()
        attachment = attach()
    }

    func attach() -> HostedSlotAttachment {
        registry.attach(fixture.occurrence, factory: probe.factory, context: fixture.context(), hostWidth: nil)
    }
}

@MainActor
private func render(_ view: some View) -> UIWindow {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
    window.rootViewController = UIHostingController(rootView: view)
    window.makeKeyAndVisible()
    window.rootViewController?.view.layoutIfNeeded()
    return window
}

@MainActor
private final class HarnessModel: ObservableObject {
    @Published var shown = true
    @Published var identity = 0
    @Published var alternate = false
    @Published var second = false
    @Published var otherScreen = false
    @Published var hostWidth: CGFloat? = 320
    @Published var isEnabled = true
}

@MainActor
private final class RecordingRenderer: AdaptyHostedElementRenderer {
    private(set) var events: [String] = []
    private(set) var enabled: [Bool] = []
    /// `id` from the payload of every delivered context.
    private(set) var ids: [String] = []
    /// Screen instance id of every delivered context.
    private(set) var screens: [String] = []
    private(set) var slot: (any AdaptySlotAttachment)?
    var attachment: HostedSlotAttachment { slot as! HostedSlotAttachment }

    func attached(_ slot: any AdaptySlotAttachment, context: AdaptyUICustomElementContext) {
        self.slot = slot
        record("attached", context)
    }

    func update(context: AdaptyUICustomElementContext) {
        record("update", context)
    }

    /// Offers are kept apart from the lifecycle events (Task 3b sizing has its own suite).
    private(set) var offers: [AdaptySlotOffer] = []

    func offer(_ offer: AdaptySlotOffer) {
        offers.append(offer)
    }

    func disposed() {
        events.append("disposed")
    }

    private func record(_ event: String, _ context: AdaptyUICustomElementContext) {
        let value = (context.variableJSONValue(byKey: "value") as? NSNumber).map { "\($0.intValue)" } ?? "nil"
        events.append("\(event):\(value)")
        enabled.append(context.isEnabled)
        ids.append(context.payloadDictionary?["id"] as? String ?? "?")
        screens.append(context.deliveryKey.screenInstanceId)
    }
}

@MainActor
private final class FactoryProbe {
    private(set) var renderers: [RecordingRenderer] = []

    var factory: AdaptyHostedFactory {
        { [self] in
            let renderer = RecordingRenderer()
            renderers.append(renderer)
            return renderer
        }
    }
}

/// A rendered custom element of a flow whose per-view resolver is a hosted composite.
@MainActor
private final class Harness {
    let fixture: Fixture
    let probe = FactoryProbe()
    let model = HarnessModel()
    let window: UIWindow
    let controller: UIViewController

    var configuration: AdaptyUIBuilder.FlowConfiguration { fixture.configuration }
    var renderers: [RecordingRenderer] { probe.renderers }
    var factoryInvocations: Int { probe.renderers.count }
    var renderer: RecordingRenderer { probe.renderers.last! }
    var attachment: HostedSlotAttachment { renderer.slot as! HostedSlotAttachment }

    /// Size SwiftUI gave the slot.
    var slotSize: CGSize? { attachment.container.superview?.bounds.size }

    init() throws {
        let probe = probe
        let composite = AdaptyUIHostedElements { type, _ in
            type == "rating" ? probe.factory : nil
        }
        fixture = try Fixture(resolver: composite)
        window = render(HarnessRoot(model: model, fixture: fixture))
        controller = window.rootViewController!
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    func setBound(_ value: Double) throws {
        try fixture.setBound(value)
    }

    func bind(_ child: UIView) throws -> any AdaptySlotBinding {
        try #require(attachment.bind(child: child))
    }

    func waitUntil(
        sourceLocation: SourceLocation = #_sourceLocation,
        _ condition: () -> Bool
    ) async throws {
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        try await pollUntil(sourceLocation: sourceLocation, condition)
    }

    /// A few turns of the main queue and layout passes.
    func settle() async {
        for _ in 0 ..< 5 {
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}

private struct HarnessRoot: View {
    @ObservedObject var model: HarnessModel
    let fixture: Fixture

    var body: some View {
        let configuration = fixture.configuration
        ZStack(alignment: .topLeading) {
            if model.shown {
                if model.alternate {
                    AdaptyUICustomElementView(fixture.element)
                        .padding(0)
                } else {
                    AdaptyUICustomElementView(model.second ? fixture.secondElement : fixture.element)
                        .id(model.identity)
                }
            }
        }
        .frame(width: 320, height: 200, alignment: .topLeading)
        .disabled(!model.isEnabled)
        .withScreenInstance(model.otherScreen ? fixture.otherScreen : fixture.screen)
        .withCustomElementsHostWidth(model.hostWidth)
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

/// A flow configuration with one custom element bound to a global `rating` variable.
@MainActor
private struct Fixture {
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let element: VC.CustomElement
    /// Same type and binding, another `custom_id`.
    let secondElement: VC.CustomElement
    let screen: VS.ScreenInstance
    let otherScreen: VS.ScreenInstance

    var occurrence: HostedElementOccurrence {
        HostedElementOccurrence(screenInstanceId: screen.id, navigatorId: "root", customType: element.type, customId: element.id)
    }

    private static let variable = VC.Variable(path: ["rating"], setter: nil, scope: .global, converter: nil)

    init(resolver: (any AdaptyUICustomElementsResolver)? = nil) throws {
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "screens": {
                "main": {
                  "content": { "type": "custom", "custom_id": "hero", "custom_type": "rating" }
                }
              }
            }
            """,
            configuration: .init(device: .phone)
        )
        let viewConfiguration = try schema.extractUIConfiguration(
            id: "hosted-host-test",
            withLocaleId: "en",
            envoriment: .hostedHostTest
        )
        configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "hosted-host-test",
            viewConfiguration: viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil,
            customElementsResolver: resolver
        )
        element = Self.element(id: "hero")
        secondElement = Self.element(id: "side")
        let mainScreen = try #require(viewConfiguration.screens["main"])
        screen = VS.ScreenInstance(
            id: "screen-instance",
            navigatorId: "root",
            configuration: mainScreen,
            contextPath: ["Screens", "main"]
        )
        otherScreen = VS.ScreenInstance(
            id: "screen-instance-2",
            navigatorId: "root",
            configuration: mainScreen,
            contextPath: ["Screens", "main"]
        )
        try setBound(1)
    }

    private static func element(id: String) -> VC.CustomElement {
        VC.CustomElement(
            id: id,
            type: "rating",
            assets: nil,
            strings: nil,
            bindings: ["value": variable],
            payload: "{\"id\":\"\(id)\"}",
            fallback: nil
        )
    }

    func setBound(_ value: Double) throws {
        try configuration.stateViewModel.stateHolder.current.setValue(
            variable: Self.variable,
            value: value,
            screenInstance: screen
        )
    }

    /// `payloadId` stands for the payload of another node of the same occurrence.
    func context(isEnabled: Bool = true, payloadId: String? = nil) -> AdaptyUICustomElementContext {
        AdaptyUICustomElementContext(
            element: payloadId.map(Self.element(id:)) ?? element,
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

private struct HandOffFailure: Error {}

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

    func attached(_ slot: any AdaptySlotAttachment, context: AdaptyUICustomElementContext) {
        self.slot = slot
        record("attached", context)
    }

    func update(context: AdaptyUICustomElementContext) {
        record("update", context)
    }

    func offer(_: AdaptySlotOffer) {}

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

    init(dispatch: (@MainActor (AdaptyUICustomElementContext, [String: any Sendable]) -> Bool)? = nil) throws {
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
            customElementsResolver: AdaptyUIHostedElements { type, _ in type == "rating" ? factory : nil }
        )
        screen = try #require(viewConfiguration.screens["main"])
        instance = VS.ScreenInstance(id: "screen-instance", navigatorId: "root", configuration: screen, contextPath: ["Screens", "main"])
        if let dispatch {
            configuration.customElementsViewModel.hostedElements.dispatch = dispatch
        }
        try setStackEnabled(true)
        try setOwnEnabled(true)

        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = UIHostingController(rootView: SendRoot(model: model, configuration: configuration, screen: screen, instance: instance))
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

    func bind() throws -> any AdaptySlotBinding {
        try #require(attachment.bind(child: UIView()))
    }

    func waitUntil(sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async throws {
        window.rootViewController?.view.setNeedsLayout()
        window.rootViewController?.view.layoutIfNeeded()
        try await pollUntil(sourceLocation: sourceLocation, condition)
    }
}

private struct SendRoot: View {
    @ObservedObject var model: SendModel
    // Not the flow itself: it holds the window, which would keep both alive.
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let screen: VC.Screen
    let instance: VS.ScreenInstance

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.shown {
                AdaptyUIElementView(screen.content, screenHolderBuilder: { EmptyView() })
            }
        }
        .frame(width: 320, height: 200, alignment: .topLeading)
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

private extension Array {
    var single: Element? { count == 1 ? first : nil }
}

private extension VC.EnvironmentConstants {
    static let hostedHostTest = Self(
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

/// One element shown by two navigators whose screen instances share an id.
private struct TwoNavigators: View {
    let fixture: Fixture

    var body: some View {
        let configuration = fixture.configuration
        VStack {
            ForEach(["root", "overlay"], id: \.self) { navigatorId in
                AdaptyUICustomElementView(fixture.element)
                    .withScreenInstance(VS.ScreenInstance(
                        id: fixture.screen.id,
                        navigatorId: navigatorId,
                        configuration: fixture.screen.configuration,
                        contextPath: fixture.screen.contextPath
                    ))
            }
        }
        .frame(width: 320, height: 200, alignment: .topLeading)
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

/// The real flow renderer over two navigators, `default` and `sheet`. Each has a custom element
/// `rating:bar` in its own content, next to the screen holder; the screen `main` has `rating:inner`,
/// the screen `twin` has a `rating:bar` as well.
@MainActor
private final class NavigatorFlow {
    let configuration: AdaptyUIBuilder.FlowConfiguration
    private let probe = FactoryProbe()
    private let screens: [String: VC.Screen]
    private let window: UIWindow

    init() throws {
        func bar(_ owner: String) -> String {
            #"{ "type": "custom", "custom_id": "bar", "custom_type": "rating", "payload": "{\"id\":\"\#(owner)\"}" }"#
        }
        func navigator(_ owner: String, order: Int) -> String {
            """
            {
              "order": \(order),
              "content": {
                "type": "v_stack",
                "content": [
                  \(bar(owner)),
                  { "type": "screen_holder" }
                ]
              }
            }
            """
        }
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "navigators": { "default": \(navigator("root", order: 0)), "sheet": \(navigator("sheet", order: 1)) },
              "screens": {
                "main": { "content": { "type": "custom", "custom_id": "inner", "custom_type": "rating" } },
                "twin": { "content": \(bar("screen")) }
              }
            }
            """,
            configuration: .init(device: .phone)
        )
        let viewConfiguration = try schema.extractUIConfiguration(
            id: "hosted-navigators-test",
            withLocaleId: "en",
            envoriment: .hostedHostTest
        )
        let probe = probe
        let configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "hosted-navigators-test",
            viewConfiguration: viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil,
            customElementsResolver: AdaptyUIHostedElements { _, _ in probe.factory }
        )
        self.configuration = configuration
        screens = viewConfiguration.screens
        window = render(
            AdaptyUIFlowRendererView()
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
        )
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    func present(_ instanceId: String, in navigatorId: String, screen: String = "main") {
        let instance = VS.ScreenInstance(id: instanceId, navigatorId: navigatorId, configuration: screens[screen]!, contextPath: ["Screens", screen])
        configuration.screensViewModel.present(screen: instance, transitionId: "none", completion: nil)
    }

    /// Renderers of the elements with this `custom_id`, in attach order.
    func renderers(_ customId: String) -> [RecordingRenderer] {
        probe.renderers.filter { $0.attachment.occurrence.customId == customId }
    }

    /// The renderer whose element carries `owner` in its payload.
    func renderer(_ customId: String, of owner: String) -> RecordingRenderer? {
        renderers(customId).first { $0.ids.first == owner }
    }

    func waitUntil(sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async throws {
        try await pollUntil(sourceLocation: sourceLocation) {
            window.rootViewController?.view.layoutIfNeeded()
            return condition()
        }
    }

    func settle() async {
        for _ in 0 ..< 5 {
            window.rootViewController?.view.setNeedsLayout()
            window.rootViewController?.view.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}

/// Containers a preference has to pass on its way to the flow root.
enum SlotContainer: CaseIterable {
    case plain, scroll, overlay, background
}

@MainActor
private final class SlotNodesModel: ObservableObject {
    @Published var nodes: [String]
    var fallbacksMade = 0

    init(_ nodes: [String]) { self.nodes = nodes }
}

/// Live nodes of one occurrence, named by tags. The payload `id` is the tag up to `#`, so `A#2` is a
/// new view of the element `A`. The authored fallback of a node carries its name.
@MainActor
private final class SlotNodes {
    let fixture: Fixture
    let probe = FactoryProbe()
    let registry = AdaptyUIHostedElementRegistry()
    let model: SlotNodesModel
    private let window: UIWindow

    var renderer: RecordingRenderer { probe.renderers[0] }
    var attachment: HostedSlotAttachment { renderer.attachment }

    init(_ nodes: [String], container: SlotContainer = .plain) throws {
        let fixture = try Fixture()
        self.fixture = fixture
        let model = SlotNodesModel(nodes)
        self.model = model
        let contexts = Dictionary(uniqueKeysWithValues: ["A", "B", "C"].map { ($0, fixture.context(payloadId: $0)) })
        window = render(SlotNodesRoot(model: model, container: container) { [registry, probe] tag in
            let id = String(tag.prefix { $0 != "#" })
            return AdaptyUIHostedElementSlot(
                registry: registry,
                occurrence: fixture.occurrence,
                factory: probe.factory,
                context: contexts[id]!,
                hostWidth: 320,
                fallback: AnyView(NamedFallback(name: id) { model.fallbacksMade += 1 })
            )
        })
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    /// Binds a child 80 × 40 and waits until the slot shows it.
    func makeReady() async throws -> UIView {
        try await pollUntil { probe.renderers.first?.offers.first != nil }
        let child = UIView()
        let binding = try #require(attachment.bind(child: child))
        binding.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 1)
        try await pollUntil {
            layout()
            return attachment.container.isGateOpen && attachment.container.superview?.bounds.width == 80
        }
        await settle()
        return child
    }

    /// One update and the turn after it.
    func change(to nodes: [String], animated: Bool = false) async throws {
        withAnimation(animated ? .linear(duration: 0.3) : nil) { model.nodes = nodes }
        layout()
        await settle(turns: 1)
    }

    func layout() {
        window.rootViewController?.view.setNeedsLayout()
        window.rootViewController?.view.layoutIfNeeded()
    }

    func settle(turns: Int = 10) async {
        for _ in 0 ..< turns {
            await mainQueueTurn()
            layout()
        }
    }

    /// Names of the fallbacks in the window, sorted.
    var fallbacks: [String] {
        func views(_ root: UIView) -> [UIView] { [root] + root.subviews.flatMap(views) }
        return views(window).compactMap { ($0 as? NamedFallbackView)?.accessibilityIdentifier }.sorted()
    }
}

private struct SlotNodesRoot<Slot: View>: View {
    @ObservedObject var model: SlotNodesModel
    let container: SlotContainer
    let slot: (String) -> Slot

    private var nodes: some View {
        VStack {
            ForEach(model.nodes, id: \.self) { slot($0) }
        }
    }

    var body: some View {
        Group {
            switch container {
            case .plain: nodes
            case .scroll: ScrollView { nodes }
            case .overlay: Color.clear.overlay { nodes }
            case .background: Color.clear.background { nodes }
            }
        }
        .frame(width: 320, height: 400, alignment: .topLeading)
        .withCustomElementsHostWidth(320)
    }
}

private final class NamedFallbackView: UIView {}

private struct NamedFallback: UIViewRepresentable {
    let name: String
    let onMake: @MainActor () -> Void

    func makeUIView(context _: Context) -> NamedFallbackView {
        onMake()
        let view = NamedFallbackView()
        view.accessibilityIdentifier = name
        return view
    }

    func updateUIView(_: NamedFallbackView, context _: Context) {}

    func sizeThatFits(_: ProposedViewSize, uiView _: NamedFallbackView, context _: Context) -> CGSize? {
        CGSize(width: 50, height: 20)
    }
}

/// The real flow renderer with a `section` whose two branches differ in structure and show the same
/// element, with the payload ids `zero` and `one`.
@MainActor
private final class SectionFlow {
    let probe = FactoryProbe()
    private let configuration: AdaptyUIBuilder.FlowConfiguration
    private let instance: VS.ScreenInstance
    private let window: UIWindow

    private static let index = VC.Variable(path: ["tab"], setter: nil, scope: .global, converter: nil)

    init(animated: Bool) throws {
        func hero(_ id: String) -> String {
            #"{ "type": "custom", "custom_id": "hero", "custom_type": "rating", "payload": "{\"id\":\"\#(id)\"}" }"#
        }
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "screens": {
                "main": {
                  "content": {
                    "type": "section",
                    "index": { "var": "tab", "scope": "global" },
                    \(animated ? #""duration": 300,"# : "")
                    "content": [\(hero("zero")), { "type": "v_stack", "content": [\(hero("one"))] }]
                  }
                }
              }
            }
            """,
            configuration: .init(device: .phone)
        )
        let viewConfiguration = try schema.extractUIConfiguration(
            id: "hosted-section-test",
            withLocaleId: "en",
            envoriment: .hostedHostTest
        )
        let probe = probe
        let configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "hosted-section-test",
            viewConfiguration: viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil,
            customElementsResolver: AdaptyUIHostedElements { _, _ in probe.factory }
        )
        self.configuration = configuration
        instance = try VS.ScreenInstance(
            id: "main-1",
            navigatorId: "default",
            configuration: #require(viewConfiguration.screens["main"]),
            contextPath: ["Screens", "main"]
        )
        window = render(
            AdaptyUIFlowRendererView()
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
        )
        try select(0)
        configuration.screensViewModel.present(screen: instance, transitionId: "none", completion: nil)
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    func select(_ index: Int) throws {
        try configuration.stateViewModel.stateHolder.current.setValue(variable: Self.index, value: Double(index), screenInstance: instance)
    }

    func waitUntil(sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async throws {
        try await pollUntil(sourceLocation: sourceLocation) {
            window.rootViewController?.view.layoutIfNeeded()
            return condition()
        }
    }
}

private struct TwoSlots<Slot: View>: View {
    @ObservedObject var model: HarnessModel
    let slot: (CGFloat?) -> Slot

    var body: some View {
        VStack {
            slot(model.hostWidth)
            slot(model.hostWidth)
        }
    }
}
