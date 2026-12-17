//
//  HostedElementHostTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) @testable import AdaptyUIBuilder
import SwiftUI
import Testing
import UIKit

/// Host of a hosted custom element: one renderer per attach that outlives transient view
/// lifetime, the binding lease, and the host width input of the flow root.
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

    @Test("the container gate takes input only while the element is enabled; drawing stays")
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
            _ = try harness.bindMounted(child)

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
            #expect(first.beginBinding(child: UIView()) == nil)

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
            registry.attach(fixture.occurrence, claimant: ObjectIdentifier(probe), factory: probe.factory, context: fixture.context(), hostWidth: nil)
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
        let claimant = ObjectIdentifier(probe)
        let attach = {
            registry.attach(fixture.occurrence, claimant: claimant, factory: probe.factory, context: fixture.context(), hostWidth: nil)
        }
        func show(_ frame: AdaptyUIHostedElementFrameView, _ slot: AdaptyUIHostedSlotSizing) {
            let attachment = attach()
            attachment.show(in: frame, sizing: slot)
            attachment.sizing = slot
            slot.attachment = attachment
        }
        let (a, b, c) = (AdaptyUIHostedElementFrameView(), AdaptyUIHostedElementFrameView(), AdaptyUIHostedElementFrameView())
        let (sa, sb, sc) = (AdaptyUIHostedSlotSizing(), AdaptyUIHostedSlotSizing(), AdaptyUIHostedSlotSizing())
        show(a, sa)
        let attachment = attach()

        // Three live nodes: exactly one owner, the rest contested.
        show(b, sb)
        show(c, sc)
        #expect(attachment.container.superview === c)
        #expect(sc.attachment === attachment && !sc.isContested)
        #expect(sa.isContested && sb.isContested)
        #expect(sa.attachment == nil && sb.attachment == nil)
        #expect(probe.renderers.single?.events == ["attached:1"])

        // The owner leaves: the latest waiter takes over, the attachment is not ended.
        c.dismantle()
        try await Task.sleep(for: .milliseconds(50))
        #expect(!attachment.isDisposed)
        #expect(attachment.container.superview === b)
        #expect(sb.attachment === attachment && !sb.isContested)
        #expect(sa.isContested)

        // A waiting node that leaves is forgotten; the last owner leaving ends the occurrence.
        a.dismantle()
        b.dismantle()
        try await pollUntil { attachment.isDisposed }
        #expect(probe.renderers.single?.events == ["attached:1", "disposed"])
    }

    @Test("An outgoing view of a removal transition does not keep the attachment from the incoming one")
    func outgoingViewYieldsToIncoming() async throws {
        let fixture = try Fixture()
        let probe = FactoryProbe()
        let registry = AdaptyUIHostedElementRegistry()
        let claimant = ObjectIdentifier(probe)
        let attachment = registry.attach(fixture.occurrence, claimant: claimant, factory: probe.factory, context: fixture.context(), hostWidth: nil)
        let outgoing = AdaptyUIHostedElementFrameView()
        let outgoingSlot = AdaptyUIHostedSlotSizing()
        attachment.show(in: outgoing, sizing: outgoingSlot)
        attachment.sizing = outgoingSlot

        // The incoming node is made while the outgoing one is still alive.
        let incoming = AdaptyUIHostedElementFrameView()
        let incomingSlot = AdaptyUIHostedSlotSizing()
        attachment.show(in: incoming, sizing: incomingSlot)
        attachment.sizing = incomingSlot
        incomingSlot.attachment = attachment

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

    @Test("An animated switch between two branches with the same occurrence shows the ready content on the incoming node")
    func animatedBranchSwitchKeepsTheIncomingNode() async throws {
        let fixture = try Fixture()
        let probe = FactoryProbe()
        let registry = AdaptyUIHostedElementRegistry()
        let claimant = ObjectIdentifier(probe)
        let context = fixture.context()
        let model = HarnessModel()
        let root = AnimatedBranches(model: model) { tag in
            AdaptyUIHostedElementSlot(
                source: .occurrence(registry, fixture.occurrence, claimant: claimant),
                factory: probe.factory,
                context: context,
                hostWidth: 320,
                fallback: AnyView(Color.red.frame(height: 20))
            ).id(tag)
        }
        let window = render(root)
        try await pollUntil { probe.renderers.count == 1 }
        let attachment = try #require(registry.peek(fixture.occurrence))
        let child = UIView()
        let binding = try #require(attachment.beginBinding(child: child))
        binding.mountPoint.addSubview(child)
        binding.didMount()
        try await pollUntil { probe.renderers[0].offers.first != nil }
        binding.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
        try await pollUntil { attachment.isReady }

        model.alternate = true
        // The outgoing node waits with its fallback while it is removed; the incoming one shows the content.
        try await pollUntil(timeout: .seconds(5)) {
            window.rootViewController?.view.layoutIfNeeded()
            return attachment.container.window != nil && attachment.container.isGateOpen
                && attachment.sizing?.isContested == false && attachment.sizing?.attachment === attachment
        }
        // The removal transition is over: still one renderer, still shown, never ended.
        try await Task.sleep(for: .milliseconds(600))
        window.rootViewController?.view.layoutIfNeeded()
        #expect(probe.renderers.count == 1)
        #expect(probe.renderers[0].events == ["attached:1"])
        #expect(!attachment.isDisposed)
        #expect(attachment.container.window != nil && attachment.container.isGateOpen)
        #expect(attachment.sizing?.isContested == false)
        withExtendedLifetime(window) {}
    }

    @Test("A real duplicate in a hosting controller keeps one owner across parent updates")
    func duplicateSurvivesParentUpdates() async throws {
        let fixture = try Fixture()
        let probe = FactoryProbe()
        let registry = AdaptyUIHostedElementRegistry()
        let claimant = ObjectIdentifier(probe)
        let context = fixture.context()
        let model = HarnessModel()
        let root = TwoSlots(model: model) { width in
            AdaptyUIHostedElementSlot(
                source: .occurrence(registry, fixture.occurrence, claimant: claimant),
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

    @Test("Releasing the hosted elements disposes each attachment once")
    func explicitReleaseDisposesOnce() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }
            let child = UIView()
            _ = try harness.bindMounted(child)

            harness.configuration.customElementsViewModel.releaseHostedElements()
            #expect(harness.renderer.events == ["attached:1", "disposed"])
            #expect(child.superview == nil)

            // Releasing again or removing the released occurrence sends nothing more.
            harness.configuration.customElementsViewModel.releaseHostedElements()
            harness.model.shown = false
            await harness.settle()
            #expect(harness.renderers.count == 1)
            #expect(harness.renderer.events == ["attached:1", "disposed"])
        }
    }

    @Test("Release is not terminal: an element mounted later gets a fresh attachment")
    func releaseIsNotTerminal() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }
            let released = harness.attachment

            harness.configuration.customElementsViewModel.releaseHostedElements()
            await harness.settle()
            // The still-mounted slot is not re-attached by itself.
            #expect(harness.renderers.count == 1)

            harness.model.shown = false
            await harness.settle()
            harness.model.shown = true
            try await harness.waitUntil { harness.renderers.count == 2 }
            #expect(harness.renderers[0].events == ["attached:1", "disposed"])
            #expect(harness.renderers[1].events == ["attached:1"])
            #expect(harness.attachment !== released)
            #expect(harness.attachment.container.window != nil)

            // The fresh attachment still ends with the occurrence.
            harness.model.shown = false
            try await harness.waitUntil { harness.renderers[1].events.last == "disposed" }
            #expect(harness.renderers[1].events == ["attached:1", "disposed"])
        }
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
                claimant: ObjectIdentifier(probe),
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
            let binding = try harness.bindMounted(child)
            binding.submitMeasuredSize(CGSize(width: 120, height: 40), forOffer: 0)

            try harness.setBound(4)
            try await harness.waitUntil { harness.renderer.events.count == 2 }

            #expect(harness.factoryInvocations == 1)
            #expect(harness.renderer.events == ["attached:1", "update:4"])
            #expect(binding.mountPoint === harness.attachment.container)
            #expect(child.superview === binding.mountPoint)
            #expect(harness.attachment.frame == CGSize(width: 120, height: 40))
            // The lease is still live.
            binding.submitMeasuredSize(CGSize(width: 120, height: 48), forOffer: 0)
            #expect(harness.attachment.frame == CGSize(width: 120, height: 48))
        }
    }

    @Test("A replaced or disposed child is removed only while still in the mount point")
    func replacedChildIsRemovedOnlyIfStillParented() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }
            let attachment = harness.attachment
            let container = attachment.container
            let elsewhere = UIView()

            // Still in the mount point: removed on replacement, the old lease is revoked.
            let a = UIView()
            let leaseA = try harness.bindMounted(a)
            let b = UIView()
            let leaseB = try harness.bindMounted(b)
            #expect(a.superview == nil)
            #expect(b.superview === container)
            leaseA.submitMeasuredSize(CGSize(width: 10, height: 10), forOffer: 0)
            leaseA.didMount()
            leaseA.releaseBinding()
            #expect(attachment.frame == nil)
            #expect(b.superview === container)
            leaseB.submitMeasuredSize(CGSize(width: 30, height: 20), forOffer: 0)
            #expect(attachment.frame == CGSize(width: 30, height: 20))

            // Moved elsewhere meanwhile: the new parent keeps it.
            elsewhere.addSubview(b)
            let c = UIView()
            _ = try harness.bindMounted(c)
            #expect(b.superview === elsewhere)

            // The same on disposal.
            harness.model.shown = false
            try await harness.waitUntil { attachment.isDisposed }
            #expect(c.superview == nil)
            #expect(b.superview === elsewhere)
            #expect(attachment.beginBinding(child: UIView()) == nil)
        }
    }

    @Test("A new child or a new attach starts without the old geometry")
    func reattachClearsGeometry() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness()
            try await harness.waitUntil { harness.renderers.count == 1 }

            let leaseA = try harness.bindMounted(UIView())
            leaseA.submitMeasuredSize(CGSize(width: 120, height: 40), forOffer: 0)
            try await harness.waitUntil { harness.slotSize == CGSize(width: 120, height: 40) }

            // A new child starts without the old frame (0 × 1); the revoked lease cannot bring it back.
            let leaseB = try harness.bindMounted(UIView())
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

    @Test("The composite's public witness returns a standalone hosting view for a claimed type")
    func compositeWitnessReturnsHostingViewForClaimedType() async throws {
        try await withGlobalResolver(nil) {
            let fixture = try Fixture()
            let probe = FactoryProbe()
            let composite = AdaptyUIHostedElements(ordinary: nil) { type, _ in
                type == "rating" ? probe.factory : nil
            }

            let view = try #require(composite.view(forType: "rating", id: "hero", context: fixture.context()))
            #expect(composite.view(forType: "other", id: "hero", context: fixture.context()) == nil)
            #expect(probe.renderers.isEmpty)

            // Mounted, it attaches one renderer; removed, it disposes it (no registry, no fallback).
            let model = HarnessModel()
            let window = render(StandaloneRoot(model: model, content: view))
            defer { window.isHidden = true }
            try await pollUntil { probe.renderers.count == 1 }
            #expect(probe.renderers.single?.events == ["attached:1"])
            let attachment = try #require(probe.renderers.single?.slot as? HostedSlotAttachment)
            #expect(attachment.hostWidth == nil)

            model.shown = false
            try await pollUntil { probe.renderers.single?.events.last == "disposed" }
            #expect(probe.renderers.single?.events == ["attached:1", "disposed"])

            // A foreign resolver wrapping the composite reaches it only through the witness:
            // UIBuilder sees ordinary content.
            let foreign = ForeignWrapper(inner: composite)
            #expect(fixture.resolve(with: foreign).isOrdinary)
            #expect(fixture.resolve(with: composite).isHosted)
        }
    }
}

// MARK: - Harness

@MainActor
private func withGlobalResolver(
    _ resolver: (any AdaptyUICustomElementsResolver)?,
    _ body: () async throws -> Void
) async rethrows {
    let saved = AdaptyUIBuilder.customElementsResolver
    AdaptyUIBuilder.setCustomElementsResolver(resolver)
    defer { AdaptyUIBuilder.setCustomElementsResolver(saved) }
    try await body()
}

/// Lets SwiftUI and the main queue run until `condition` holds.
@MainActor
private func pollUntil(
    timeout: Duration = .seconds(3),
    sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: () -> Bool
) async throws {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else {
            // Thrown so that a test does not go on to index into state that never arrived.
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
    private(set) var slot: (any AdaptySlotAttachment)?

    func attached(_ slot: any AdaptySlotAttachment, context: AdaptyUICustomElementContext, visibility: AdaptySlotVisibility) {
        self.slot = slot
        record("attached", context)
        // Visibility is derived after layout (Task 3d): before it, never interactive.
        #expect(!visibility.interactive || context.isEnabled)
    }

    func update(context: AdaptyUICustomElementContext) {
        record("update", context)
    }

    /// Offers are kept apart from the lifecycle events (Task 3b sizing has its own suite).
    private(set) var offers: [AdaptySlotOffer] = []

    func offer(_ offer: AdaptySlotOffer) {
        offers.append(offer)
    }

    /// Kept apart from the lifecycle events: derived visibility follows layout (fallback suite).
    private(set) var visibilities: [AdaptySlotVisibility] = []

    func visibilityChanged(_ visibility: AdaptySlotVisibility) {
        visibilities.append(visibility)
    }

    func disposed() {
        events.append("disposed")
    }

    private func record(_ event: String, _ context: AdaptyUICustomElementContext) {
        let value = (context.variableJSONValue(byKey: "value") as? NSNumber).map { "\($0.intValue)" } ?? "nil"
        events.append("\(event):\(value)")
        enabled.append(context.isEnabled)
        ids.append(context.payloadDictionary?["id"] as? String ?? "?")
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

@MainActor
private final class ForeignWrapper: AdaptyUICustomElementsResolver {
    let inner: AdaptyUIHostedElements

    init(inner: AdaptyUIHostedElements) {
        self.inner = inner
    }

    func view(forType type: String, id: String, context: AdaptyUICustomElementContext) -> AnyView? {
        inner.view(forType: type, id: id, context: context)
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
        let composite = AdaptyUIHostedElements(ordinary: nil) { type, _ in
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

    func bindMounted(_ child: UIView) throws -> any AdaptySlotBinding {
        let binding = try #require(attachment.beginBinding(child: child))
        binding.mountPoint.addSubview(child)
        binding.didMount()
        return binding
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

private struct StandaloneRoot: View {
    @ObservedObject var model: HarnessModel
    let content: AnyView

    var body: some View {
        ZStack(alignment: .topLeading) {
            if model.shown { content }
        }
        .frame(width: 320, height: 200, alignment: .topLeading)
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
        HostedElementOccurrence(screenInstanceId: screen.id, customType: element.type, customId: element.id)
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

    func resolve(with perView: (any AdaptyUICustomElementsResolver)?) -> CustomElementResolution {
        AdaptyUICustomElementsViewModel(customElementsResolver: perView)
            .resolveCustomElement(type: element.type, id: element.id, context: context())
    }
}

private extension CustomElementResolution {
    var isOrdinary: Bool {
        if case .ordinary = self { true } else { false }
    }

    var isHosted: Bool {
        if case .hosted = self { true } else { false }
    }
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

private struct AnimatedBranches<Slot: View>: View {
    @ObservedObject var model: HarnessModel
    let slot: (String) -> Slot

    var body: some View {
        VStack {
            if model.alternate {
                slot("B").transition(.opacity)
            } else {
                slot("A").transition(.opacity)
            }
        }
        .animation(.linear(duration: 0.3), value: model.alternate)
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
