//
//  HostedElementFallbackTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) @testable import AdaptyUIBuilder
import SwiftUI
import Testing
import UIKit

/// Surrender, authored fallback, readiness and the input gate of a hosted custom element (D1, D4).
@Suite("Hosted custom element fallback", .serialized)
@MainActor
struct HostedElementFallbackTests {
    @Test("Surrender is latched per occurrence: the ordinary resolver takes it, the other occurrence stays hosted")
    func surrenderIsLatchedPerOccurrence() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: true)
            harness.model.showsSide = true
            try await harness.waitUntil { harness.probe.renderers.count == 2 }
            let hero = try #require(harness.renderer("hero"))
            let side = try #require(harness.renderer("side"))

            // A send waiting for the bind settles `detached` on surrender.
            var results: [AdaptySlotSendResult] = []
            hero.attachment.send(["n": 1]) { results.append($0) }
            #expect(results.isEmpty)

            hero.attachment.surrender(.rendererUnavailable)
            #expect(results == [.detached])
            #expect(hero.attachment.surrenderReason == .rendererUnavailable)
            #expect(hero.attachment.isRetired)
            #expect(hero.attachment.beginBinding(child: UIView()) == nil)
            hero.attachment.send(["n": 2]) { results.append($0) }
            #expect(results == [.detached, .detached])

            try await harness.waitUntil { harness.usable == ["cta:side", "rating:hero"] }
            try await harness.waitUntil { hero.events == ["attached", "disposed"] }
            #expect(side.events == ["attached"])
            #expect(!side.attachment.isRetired && side.attachment.container.window != nil)

            // Re-evaluating the bodies does not claim the occurrence again; a repeat is a no-op.
            harness.configuration.customElementsViewModel.objectWillChange.send()
            hero.attachment.surrender(.rendererFailed)
            await harness.settle()
            #expect(harness.probe.renderers.count == 2)
            #expect(hero.events == ["attached", "disposed"])
            #expect(hero.attachment.surrenderReason == .rendererUnavailable)

            // The latch outlives a non-terminal release; the other occurrence attaches again.
            harness.configuration.customElementsViewModel.releaseHostedElements()
            harness.model.shown = false
            await harness.settle()
            harness.model.shown = true
            try await harness.waitUntil { harness.probe.renderers.count == 3 }
            #expect(harness.probe.renderers[2].id == "side")
            try await harness.waitUntil { harness.usable == ["cta:side", "rating:hero"] }
        }
    }

    @Test("Without an ordinary resolver a surrendered ready slot hands over to the authored fallback in one update")
    func surrenderWithoutOrdinaryShowsAuthoredFallback() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false)
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            let content = ContentButton("content:hero")
            try harness.bindMounted(content, to: hero.attachment).submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
            try await harness.waitUntil { harness.usable == ["content:hero"] }

            hero.attachment.surrender(.rendererUnavailable)
            #expect(!hero.attachment.container.isGateOpen)
            // The next candidate is in place in the same update: no frame without a usable subtree.
            harness.controller.view.layoutIfNeeded()
            #expect(harness.usable == ["cta:hero"])
            #expect(content.superview == nil)

            // The fallback's CTA is operable.
            let cta = try #require(harness.view("cta:hero"))
            let center = cta.convert(CGPoint(x: cta.bounds.midX, y: cta.bounds.midY), to: harness.window)
            let hit = try #require(harness.window.hitTest(center, with: nil))
            #expect(hit === cta || hit.isDescendant(of: cta))
            try await harness.waitUntil { hero.events == ["attached", "disposed"] }
        }
    }

    @Test("The authored fallback stays until the first usable frame: mounted and at least 1 px wide")
    func fallbackShownUntilFirstUsableFrame() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false)
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            try await harness.waitUntil { harness.usable == ["cta:hero"] }
            // The fallback sizes the slot exactly as it would alone.
            #expect(harness.slotSize("hero") == CGSize(width: 100, height: 30))

            // A sample before the mount is confirmed.
            let first = ContentButton("content:hero")
            let lease = try #require(hero.attachment.beginBinding(child: first))
            lease.mountPoint.addSubview(first)
            lease.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
            await harness.settle()
            #expect(!hero.attachment.isReady)
            #expect(harness.usable == ["cta:hero"])

            // A confirmed mount without a sample (a new binding clears the frame).
            let second = ContentButton("content:hero")
            let mounted = try harness.bindMounted(second, to: hero.attachment)
            await harness.settle()
            #expect(!hero.attachment.isReady)
            #expect(harness.usable == ["cta:hero"])

            // Zero width is not usable.
            mounted.submitMeasuredSize(CGSize(width: 0, height: 40), forOffer: 0)
            await harness.settle()
            #expect(!hero.attachment.isReady)
            #expect(harness.usable == ["cta:hero"])

            // Zero height is: answered 1 high.
            mounted.submitMeasuredSize(CGSize(width: 80, height: 0), forOffer: 0)
            #expect(hero.attachment.isReady)
            try await harness.waitUntil { harness.usable == ["content:hero"] }
            try await harness.waitUntil { harness.slotSize("hero") == CGSize(width: 80, height: 1) }
            #expect(harness.markers.made["cta:hero"] == 1)
        }
    }

    @Test("A sample that came before the mount counts once the mount is confirmed")
    func sampleBeforeMountCountsOnceMounted() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false)
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            let content = ContentButton("content:hero")
            let lease = try #require(hero.attachment.beginBinding(child: content))
            lease.mountPoint.addSubview(content)
            lease.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
            #expect(!hero.attachment.isReady)

            lease.didMount()
            #expect(hero.attachment.isReady)
            try await harness.waitUntil { harness.usable == ["content:hero"] }
        }
    }

    @Test("No usable frame 3 s after the slot first became visible surrenders renderer_unavailable")
    func readinessDeadlineSurrenders() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false)
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            try await harness.waitUntil { hero.visibilities.last?.visible == true }
            await harness.settle()

            // Scheduled once, when the first visibility was published.
            #expect(harness.deadlines.live.map(\.delay) == [3_000])
            #expect(harness.timeline == ["visible:hero", "deadline:3000"])
            #expect(HostedSlotReadiness.deadlineMillis == 3_000)

            let fallbackFrame = try #require(harness.frameInWindow("cta:hero"))
            var results: [AdaptySlotSendResult] = []
            hero.attachment.send(["n": 1]) { results.append($0) }
            #expect(results.isEmpty)

            harness.deadlines.fire()
            #expect(hero.attachment.surrenderReason == .rendererUnavailable)
            #expect(results == [.detached])
            harness.controller.view.layoutIfNeeded()
            #expect(harness.usable == ["cta:hero"])
            // Laid out as before the surrender: no shift.
            #expect(harness.frameInWindow("cta:hero") == fallbackFrame)
            try await harness.waitUntil { hero.events == ["attached", "disposed"] }
            await harness.settle()
            #expect(harness.usable == ["cta:hero"])
            #expect(harness.frameInWindow("cta:hero") == fallbackFrame)
            #expect(harness.probe.renderers.count == 1)
        }
    }

    @Test("The deadline starts at the first visibility and is not restarted by a window detach or re-adoption")
    func readinessDeadlineStartsAtFirstVisibility() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false)
            harness.model.topInset = 1_000
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            try await Task.sleep(for: .milliseconds(300))
            await harness.settle()
            #expect(hero.visibilities.allSatisfy { !$0.visible })
            #expect(harness.deadlines.entries.isEmpty)

            harness.model.topInset = 0
            try await harness.waitUntil { hero.visibilities.last?.visible == true }
            #expect(harness.deadlines.live.count == 1)

            // Window detach: hidden, then visible again; the deadline is the same one.
            let rootView = try #require(harness.controller.view)
            rootView.removeFromSuperview()
            try await pollUntil { hero.visibilities.last?.visible == false }
            harness.window.addSubview(rootView)
            try await harness.waitUntil { hero.visibilities.last?.visible == true }
            // Re-adoption under a new view identity.
            harness.model.identity += 1
            await harness.settle()
            try await harness.waitUntil { hero.visibilities.last?.visible == true }
            #expect(harness.deadlines.entries.count == 1)
            #expect(harness.deadlines.live.count == 1)
            #expect(harness.probe.renderers.count == 1)

            // The first usable frame cancels it.
            try harness.bindMounted(ContentButton("content:hero"), to: hero.attachment)
                .submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
            #expect(harness.deadlines.live.isEmpty)
            #expect(hero.attachment.surrenderReason == nil)
        }
    }

    @Test("Exactly one accessible subtree: the fallback before readiness, the content after")
    func exactlyOneAccessibleSubtree() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false)
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            let content = ContentButton("content:hero")
            let lease = try harness.bindMounted(content, to: hero.attachment)
            await harness.settle()
            #expect(content.window != nil)
            #expect(harness.usable == ["cta:hero"])
            #expect(!hero.attachment.container.isGateOpen)

            lease.submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
            try await harness.waitUntil { harness.usable == ["content:hero"] }
            #expect(hero.attachment.container.isGateOpen)
            #expect(harness.view("cta:hero") == nil)
        }
    }

    @Test("A reservation (no authored fallback) exposes nothing before the first usable frame")
    func reservationExposesNothingBeforeReady() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false)
            harness.model.showsHero = false
            harness.model.showsBare = true
            try await harness.waitUntil { harness.renderer("bare") != nil }
            let bare = try #require(harness.renderer("bare"))
            let content = ContentButton("content:bare")
            let lease = try harness.bindMounted(content, to: bare.attachment)
            lease.submitMeasuredSize(CGSize(width: 0, height: 40), forOffer: 0)
            await harness.settle()
            #expect(content.window != nil)
            #expect(harness.usable.isEmpty)

            lease.submitMeasuredSize(CGSize(width: 90, height: 40), forOffer: 0)
            try await harness.waitUntil { harness.usable == ["content:bare"] }
        }
    }

    @Test("A collapsed slot (zero width) is neither visible nor interactive and hides the adopted subtree")
    func collapsedSlotIsNotInteractive() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false)
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            try harness.bindMounted(ContentButton("content:hero"), to: hero.attachment)
                .submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
            try await harness.waitUntil { harness.usable == ["content:hero"] && hero.visibilities.last?.visible == true }

            harness.model.heroWidth = 0
            try await harness.waitUntil { harness.slotSize("hero")?.width == 0 }
            try await harness.waitUntil { hero.visibilities.last == AdaptySlotVisibility(visible: false, interactive: false) }
            #expect(!hero.attachment.container.isGateOpen)
            #expect(harness.usable.isEmpty)

            harness.model.heroWidth = nil
            try await harness.waitUntil { harness.usable == ["content:hero"] }
            try await harness.waitUntil { hero.visibilities.last == AdaptySlotVisibility(visible: true, interactive: true) }
        }
    }

    @Test("Visibility follows the geometry and the effective enabled state, published after layout")
    func visibilityFollowsGeometryAndEnabled() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false)
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            // `attached` comes before any layout: not visible yet.
            #expect(hero.visibilities.first == AdaptySlotVisibility(visible: false, interactive: false))
            try await harness.waitUntil { hero.visibilities.last == AdaptySlotVisibility(visible: true, interactive: true) }

            harness.model.isEnabled = false
            try await harness.waitUntil { hero.visibilities.last == AdaptySlotVisibility(visible: true, interactive: false) }
            harness.model.isEnabled = true
            try await harness.waitUntil { hero.visibilities.last == AdaptySlotVisibility(visible: true, interactive: true) }
            #expect(hero.visibilities.count == 4)
        }
    }

    @Test("The slot clips the adopted subtree on both axes")
    func clipsOnBothAxes() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false)
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            let child = ContentButton("content:hero")
            child.backgroundColor = .red
            child.frame = CGRect(x: 0, y: 0, width: 300, height: 300)
            try harness.bindMounted(child, to: hero.attachment).submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
            try await harness.waitUntil { harness.usable == ["content:hero"] && harness.slotSize("hero") == CGSize(width: 80, height: 40) }

            let slot = hero.attachment.container.convert(hero.attachment.container.bounds, to: harness.window)
            let image = harness.snapshot()
            #expect(image.isRed(at: CGPoint(x: slot.minX + 10, y: slot.minY + 10)))
            #expect(!image.isRed(at: CGPoint(x: slot.minX + 120, y: slot.minY + 10)))
            #expect(!image.isRed(at: CGPoint(x: slot.minX + 10, y: slot.minY + 80)))
        }
    }

    @Test("A renderer that fails in attached surrenders renderer_failed; the factory never runs again")
    func failingRendererSurrendersRendererFailed() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: true, failingIds: ["hero"])
            try await harness.waitUntil { harness.usable == ["rating:hero"] }
            let hero = try #require(harness.renderer("hero"))
            #expect(hero.attachment.surrenderReason == .rendererFailed)
            try await harness.waitUntil { hero.events == ["attached", "disposed"] }

            harness.configuration.customElementsViewModel.objectWillChange.send()
            harness.model.identity += 1
            await harness.settle()
            #expect(harness.probe.renderers.count == 1)
            #expect(harness.usable == ["rating:hero"])
        }
    }

    @Test("A ready slot adopted again under a new view identity composes no fallback")
    func readySlotReadoptionShowsNoFallback() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false)
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            let content = ContentButton("content:hero")
            try harness.bindMounted(content, to: hero.attachment).submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
            try await harness.waitUntil { harness.usable == ["content:hero"] }
            let made = harness.markers.made["cta:hero"]

            harness.model.identity += 1
            await harness.settle()
            #expect(harness.markers.made["cta:hero"] == made)
            #expect(harness.usable == ["content:hero"])
            #expect(harness.probe.renderers.count == 1)
            #expect(content.superview === hero.attachment.container)
        }
    }

    @Test("A surrendered attachment shown by no frame still ends: disposed once, one turn later")
    func surrenderedAttachmentEndsWithoutFrame() async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false)
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let registry = harness.configuration.customElementsViewModel.hostedElements
            let occurrence = HostedElementOccurrence(screenInstanceId: "elsewhere", customType: "rating", customId: "hero")
            let claimant = ObjectIdentifier(harness)
            let attachment = registry.attach(
                occurrence,
                claimant: claimant,
                factory: harness.probe.factory(for: "hero"),
                context: harness.fixture.context(for: harness.fixture.hero),
                hostWidth: 320
            )
            let renderer = try #require(harness.probe.renderers.last)
            attachment.surrender(.rendererFailed)
            #expect(registry.surrenderedClaimants(of: occurrence) == [claimant])
            #expect(renderer.events == ["attached"])
            try await pollUntil { renderer.events == ["attached", "disposed"] }
            #expect(registry.peek(occurrence) == nil)
        }
    }

    enum OuterSurrender: String, CaseIterable, CustomTestStringConvertible {
        /// The outer renderer fails in `attached` (`renderer_failed`).
        case failure
        /// No usable frame 3 s after the first visibility (`renderer_unavailable`).
        case deadline
        /// A ready outer slot loses its runtime (`renderer_unavailable` from the plugin).
        case readyLoss

        var testDescription: String { rawValue }
    }

    @Test("After the outer composite surrenders, a nested composite claims the occurrence on a fresh slot", arguments: OuterSurrender.allCases)
    func nestedCompositeClaimsAfterOuterSurrender(_ surrender: OuterSurrender) async throws {
        try await withGlobalResolver(nil) {
            let harness = try Harness(ordinaryServesRating: false, failingIds: surrender == .failure ? ["hero"] : [], nested: true)
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let outer = try #require(harness.probe.renderers.first)
            let registry = harness.configuration.customElementsViewModel.hostedElements
            let occurrence = HostedElementOccurrence(screenInstanceId: harness.fixture.screen.id, customType: "rating", customId: "hero")

            switch surrender {
            case .failure:
                #expect(outer.attachment.surrenderReason == .rendererFailed)
                try await harness.waitUntil { harness.innerProbe.renderers.count == 1 }
            case .deadline:
                #expect(harness.usable == ["cta:hero"])
                try await harness.waitUntil { outer.visibilities.last?.visible == true }
                harness.deadlines.fire()
                #expect(outer.attachment.surrenderReason == .rendererUnavailable)
                harness.controller.view.layoutIfNeeded()
                #expect(harness.innerProbe.renderers.count == 1)
            case .readyLoss:
                try harness.bindMounted(ContentButton("content:hero"), to: outer.attachment)
                    .submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
                try await harness.waitUntil { harness.usable == ["content:hero"] }
                outer.attachment.surrender(.rendererUnavailable)
                harness.controller.view.layoutIfNeeded()
                #expect(harness.innerProbe.renderers.count == 1)
            }
            // The outer one is latched and never claims again; the nested one attached once.
            #expect(registry.surrenderedClaimants(of: occurrence) == [harness.outerClaimant])
            let inner = try #require(harness.innerProbe.renderers.single)
            #expect(inner.attachment !== outer.attachment)
            #expect(inner.attachment.claimant == harness.innerClaimant)
            #expect(!inner.attachment.isReady)
            // Exactly one usable subtree: the fallback until the nested renderer's first usable frame.
            #expect(harness.usable == ["cta:hero"])
            #expect(inner.attachment.container.window != nil)
            try await harness.waitUntil { outer.events == ["attached", "disposed"] }

            // The nested slot has its own deadline from its first visibility.
            try await harness.waitUntil { inner.visibilities.last?.visible == true }
            #expect(harness.deadlines.live.count == 1)
            #expect(harness.usable == ["cta:hero"])

            let content = ContentButton("content:hero")
            try harness.bindMounted(content, to: inner.attachment).submitMeasuredSize(CGSize(width: 90, height: 40), forOffer: 0)
            try await harness.waitUntil { harness.usable == ["content:hero"] }
            #expect(harness.deadlines.live.isEmpty)
            try await harness.waitUntil { harness.slotSize("hero") == CGSize(width: 90, height: 40) }

            harness.configuration.customElementsViewModel.objectWillChange.send()
            await harness.settle()
            #expect(harness.probe.renderers.count == 1)
            #expect(harness.innerProbe.renderers.count == 1)
            #expect(inner.events == ["attached"])
            #expect(harness.usable == ["content:hero"])
            #expect(registry.surrenderedClaimants(of: occurrence) == [harness.outerClaimant])
        }
    }

    // MARK: Readiness (pure)

    @Test("Readiness: the deadline fires at exactly 3000 ms after the first visibility")
    func deadlineFiresAtExactly3000() {
        let time = ManualTime()
        var fired = 0
        let readiness = HostedSlotReadiness(schedule: time.schedule) { fired += 1 }
        time.advance(by: 500)
        readiness.onVisible()
        time.advance(by: 2_999)
        #expect(fired == 0)
        time.advance(by: 1)
        #expect(fired == 1)
        #expect(!readiness.isReady)
    }

    @Test("Readiness: a later visibility does not restart the deadline")
    func laterVisibilityDoesNotRestartTheDeadline() {
        let time = ManualTime()
        var fired = 0
        let readiness = HostedSlotReadiness(schedule: time.schedule) { fired += 1 }
        readiness.onVisible()
        time.advance(by: 2_000)
        readiness.onVisible()
        time.advance(by: 1_000)
        #expect(fired == 1)
        readiness.onVisible()
        time.advance(by: 5_000)
        #expect(fired == 1)
    }

    @Test("Readiness: a usable frame cancels the deadline and is latched")
    func usableFrameCancelsAndLatches() {
        let time = ManualTime()
        var fired = 0
        let readiness = HostedSlotReadiness(schedule: time.schedule) { fired += 1 }
        readiness.onVisible()
        #expect(readiness.markReady())
        #expect(time.pending == 0)
        #expect(!readiness.markReady())
        #expect(readiness.isReady)
        time.advance(by: 10_000)
        #expect(fired == 0)
        #expect(time.pending == 0)
    }

    @Test("Readiness: the end cancels the deadline; nothing starts afterwards")
    func endCancelsTheDeadline() {
        let time = ManualTime()
        var fired = 0
        let readiness = HostedSlotReadiness(schedule: time.schedule) { fired += 1 }
        readiness.onVisible()
        readiness.end()
        #expect(time.pending == 0)
        readiness.onVisible()
        #expect(time.pending == 0)
        time.advance(by: 10_000)
        #expect(fired == 0)
        #expect(!readiness.markReady())
        #expect(time.pending == 0)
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

/// Timers the test fires by hand, in schedule order.
@MainActor
private final class DeadlineClock {
    struct Entry {
        let delay: Int64
        let block: @MainActor () -> Void
        var isCancelled = false
    }

    private(set) var entries: [Entry] = []
    var onSchedule: ((Int64) -> Void)?

    var live: [Entry] { entries.filter { !$0.isCancelled } }

    var schedule: HostedDeadlineSchedule {
        { [self] delay, block in
            let index = entries.count
            entries.append(Entry(delay: delay, block: block))
            onSchedule?(delay)
            return { [weak self] in self?.entries[index].isCancelled = true }
        }
    }

    /// Fires the first live timer.
    func fire() {
        guard let index = entries.firstIndex(where: { !$0.isCancelled }) else { return }
        entries[index].isCancelled = true
        entries[index].block()
    }
}

/// Monotonic time moved by hand; due timers fire on `advance`.
@MainActor
private final class ManualTime {
    private struct Timer {
        let id: Int
        let fireAt: Int64
        let block: @MainActor () -> Void
    }

    private var now: Int64 = 0
    private var timers: [Timer] = []
    private var nextId = 0

    var pending: Int { timers.count }

    var schedule: HostedDeadlineSchedule {
        { [self] delay, block in
            nextId += 1
            let id = nextId
            timers.append(Timer(id: id, fireAt: now + delay, block: block))
            return { [weak self] in self?.timers.removeAll { $0.id == id } }
        }
    }

    func advance(by millis: Int64) {
        now += millis
        while let index = timers.firstIndex(where: { $0.fireAt <= now }) {
            timers.remove(at: index).block()
        }
    }
}

@MainActor
private final class HarnessModel: ObservableObject {
    @Published var shown = true
    @Published var showsHero = true
    @Published var showsSide = false
    @Published var showsBare = false
    @Published var heroWidth: CGFloat?
    @Published var topInset: CGFloat = 0
    @Published var identity = 0
    @Published var isEnabled = true
}

/// Native UIKit view counted per make: stands for ordinary content and for the authored fallback.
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

/// Serves `cta` (the authored fallback of the fixture) and, when asked, `rating` itself.
@MainActor
private final class OrdinaryResolver: AdaptyUICustomElementsResolver {
    let servesRating: Bool
    let markers: MarkerLog

    init(servesRating: Bool, markers: MarkerLog) {
        self.servesRating = servesRating
        self.markers = markers
    }

    func view(forType type: String, id: String, context _: AdaptyUICustomElementContext) -> AnyView? {
        guard type == "cta" || (servesRating && type == "rating") else { return nil }
        return AnyView(MarkerView(identifier: "\(type):\(id)", markers: markers).frame(width: 100, height: 30))
    }
}

/// The renderer's child: a control with an identifier.
private final class ContentButton: UIButton {
    convenience init(_ identifier: String) {
        self.init(frame: CGRect(x: 0, y: 0, width: 80, height: 40))
        accessibilityIdentifier = identifier
        isAccessibilityElement = true
    }
}

@MainActor
private final class RecordingRenderer: AdaptyHostedElementRenderer {
    let fails: Bool
    let timeline: (String) -> Void
    private(set) var events: [String] = []
    private(set) var visibilities: [AdaptySlotVisibility] = []
    private(set) var slot: (any AdaptySlotAttachment)?

    var attachment: HostedSlotAttachment { slot as! HostedSlotAttachment }
    var id: String? { (slot as? HostedSlotAttachment)?.occurrence?.customId }

    init(fails: Bool, timeline: @escaping (String) -> Void) {
        self.fails = fails
        self.timeline = timeline
    }

    func attached(_ slot: any AdaptySlotAttachment, context _: AdaptyUICustomElementContext, visibility: AdaptySlotVisibility) {
        self.slot = slot
        events.append("attached")
        record(visibility)
        if fails { slot.surrender(.rendererFailed) }
    }

    func update(context _: AdaptyUICustomElementContext) {}

    func offer(_: AdaptySlotOffer) {}

    func visibilityChanged(_ visibility: AdaptySlotVisibility) {
        record(visibility)
    }

    func disposed() {
        events.append("disposed")
    }

    private func record(_ visibility: AdaptySlotVisibility) {
        visibilities.append(visibility)
        if visibility.visible, let id { timeline("visible:\(id)") }
    }
}

@MainActor
private final class FactoryProbe {
    private(set) var renderers: [RecordingRenderer] = []
    var failingIds: Set<String> = []
    var timeline: (String) -> Void = { _ in }

    func factory(for id: String) -> AdaptyHostedFactory {
        { [self] in
            let renderer = RecordingRenderer(fails: failingIds.contains(id), timeline: timeline)
            renderers.append(renderer)
            return renderer
        }
    }
}

/// A flow whose per-view resolver is a hosted composite claiming `rating`; its ordinary resolver
/// serves the authored fallback (`cta`) and, optionally, `rating`.
@MainActor
private final class Harness {
    let fixture: Fixture
    let probe = FactoryProbe()
    let innerProbe = FactoryProbe()
    let outerClaimant: ObjectIdentifier
    let innerClaimant: ObjectIdentifier
    let markers = MarkerLog()
    let model = HarnessModel()
    let deadlines = DeadlineClock()
    private(set) var timeline: [String] = []
    let window: UIWindow
    let controller: UIViewController

    var configuration: AdaptyUIBuilder.FlowConfiguration { fixture.configuration }

    /// With `nested`, the composite's ordinary resolver is another composite claiming `rating`
    /// through `innerProbe`, whose own ordinary resolver serves the fallback.
    init(ordinaryServesRating: Bool, failingIds: Set<String> = [], nested: Bool = false) throws {
        let probe = probe
        let innerProbe = innerProbe
        probe.failingIds = failingIds
        let ordinary = OrdinaryResolver(servesRating: ordinaryServesRating, markers: markers)
        let inner = AdaptyUIHostedElements(ordinary: ordinary) { type, id in
            type == "rating" ? innerProbe.factory(for: id) : nil
        }
        let composite = AdaptyUIHostedElements(ordinary: nested ? inner : ordinary) { type, id in
            type == "rating" ? probe.factory(for: id) : nil
        }
        outerClaimant = ObjectIdentifier(composite)
        innerClaimant = ObjectIdentifier(inner)
        fixture = try Fixture(resolver: composite)
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        controller = UIHostingController(rootView: HarnessRoot(model: model, fixture: fixture))
        probe.timeline = { [weak self] in self?.timeline.append($0) }
        innerProbe.timeline = { [weak self] in self?.timeline.append("inner-\($0)") }
        deadlines.onSchedule = { [weak self] in self?.timeline.append("deadline:\($0)") }
        fixture.configuration.customElementsViewModel.hostedElements.deadlineSchedule = deadlines.schedule
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    func renderer(_ id: String) -> RecordingRenderer? {
        (probe.renderers + innerProbe.renderers).last { $0.id == id && !$0.attachment.isEnded }
            ?? probe.renderers.last { $0.id == id }
    }

    @discardableResult
    func bindMounted(_ child: UIView, to attachment: HostedSlotAttachment) throws -> any AdaptySlotBinding {
        let binding = try #require(attachment.beginBinding(child: child))
        binding.mountPoint.addSubview(child)
        binding.didMount()
        return binding
    }

    /// Identifiers of the marked views a user can see, touch and reach with accessibility, sorted.
    var usable: [String] {
        allViews(in: window).compactMap { view in
            guard let id = view.accessibilityIdentifier, isUsable(view) else { return nil }
            return id
        }.sorted()
    }

    func view(_ identifier: String) -> UIView? {
        allViews(in: window).first { $0.accessibilityIdentifier == identifier }
    }

    func frameInWindow(_ identifier: String) -> CGRect? {
        view(identifier).map { $0.convert($0.bounds, to: window) }
    }

    /// Size SwiftUI gave the slot of the hosted element `id`.
    func slotSize(_ id: String) -> CGSize? {
        renderer(id)?.attachment.container.superview?.bounds.size
    }

    func snapshot() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { context in
            window.layer.render(in: context.cgContext)
        }
    }

    func waitUntil(
        sourceLocation: SourceLocation = #_sourceLocation,
        _ condition: () -> Bool
    ) async throws {
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        try await pollUntil(sourceLocation: sourceLocation) {
            controller.view.layoutIfNeeded()
            return condition()
        }
    }

    func settle() async {
        for _ in 0 ..< 5 {
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private func allViews(in root: UIView) -> [UIView] {
        [root] + root.subviews.flatMap { allViews(in: $0) }
    }

    /// In the window, not hidden or transparent, reachable by touch and accessibility, with area left
    /// after every clipping ancestor.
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

private struct HarnessRoot: View {
    @ObservedObject var model: HarnessModel
    let fixture: Fixture

    var body: some View {
        let configuration = fixture.configuration
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(width: 1, height: model.topInset)
            if model.shown {
                if model.showsHero {
                    AdaptyUICustomElementView(fixture.hero)
                        .frame(width: model.heroWidth, alignment: .topLeading)
                        .id(model.identity)
                }
                if model.showsSide {
                    AdaptyUICustomElementView(fixture.side)
                }
                if model.showsBare {
                    AdaptyUICustomElementView(fixture.bare)
                }
            }
        }
        .frame(width: 320, height: 480, alignment: .topLeading)
        .background(Color.white)
        .disabled(!model.isEnabled)
        .withScreenInstance(fixture.screen)
        .withCustomElementsHostWidth(320)
        .withElementPool(fixture.pool)
        .environmentObject(fixture.eventBus)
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

/// `hero` and `side` claim `rating` and carry a `cta` custom element as their authored fallback;
/// `bare` has none.
@MainActor
private struct Fixture {
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let screen: VS.ScreenInstance
    let pool: [VC.Element]
    let hero: VC.CustomElement
    let side: VC.CustomElement
    let bare: VC.CustomElement
    let eventBus = AdaptyUIEventBus()

    init(resolver: any AdaptyUICustomElementsResolver) throws {
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "screens": {
                "main": {
                  "content": {
                    "type": "v_stack",
                    "content": [
                      {
                        "type": "custom", "custom_id": "hero", "custom_type": "rating",
                        "fallback": { "type": "custom", "custom_id": "hero", "custom_type": "cta" }
                      },
                      {
                        "type": "custom", "custom_id": "side", "custom_type": "rating",
                        "fallback": { "type": "custom", "custom_id": "side", "custom_type": "cta" }
                      },
                      { "type": "custom", "custom_id": "bare", "custom_type": "rating" }
                    ]
                  }
                }
              }
            }
            """,
            configuration: .init(device: .phone)
        )
        let viewConfiguration = try schema.extractUIConfiguration(
            id: "hosted-fallback-test",
            withLocaleId: "en",
            envoriment: .hostedFallbackTest
        )
        configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "hosted-fallback-test",
            viewConfiguration: viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil,
            customElementsResolver: resolver
        )
        let mainScreen = try #require(viewConfiguration.screens["main"])
        pool = mainScreen.poolElements
        let rated = pool.compactMap { element -> VC.CustomElement? in
            guard case let .custom(custom, _) = element, custom.type == "rating" else { return nil }
            return custom
        }
        hero = try #require(rated.first { $0.id == "hero" })
        side = try #require(rated.first { $0.id == "side" })
        bare = try #require(rated.first { $0.id == "bare" })
        screen = VS.ScreenInstance(
            id: "screen-instance",
            navigatorId: "root",
            configuration: mainScreen,
            contextPath: ["Screens", "main"]
        )
    }

    func context(for element: VC.CustomElement) -> AdaptyUICustomElementContext {
        AdaptyUICustomElementContext(
            element: element,
            screen: screen,
            colorScheme: .light,
            showsDebugPlaceholders: false,
            isEnabled: true,
            stateRevision: configuration.stateViewModel.stateRevision,
            assetsViewModel: configuration.assetsViewModel,
            stateViewModel: configuration.stateViewModel,
            productsViewModel: configuration.productsViewModel,
            tagResolverViewModel: configuration.tagResolverViewModel
        )
    }
}

private extension Array {
    var single: Element? { count == 1 ? first : nil }
}

private extension UIImage {
    /// The pixel at `point` (points of a scale-1 image) is mostly red.
    func isRed(at point: CGPoint) -> Bool {
        guard let cgImage else { return false }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(cgImage, in: CGRect(x: -point.x, y: point.y - CGFloat(cgImage.height) + 1, width: CGFloat(cgImage.width), height: CGFloat(cgImage.height)))
            return true
        }
        return drawn && pixel[0] > 200 && pixel[1] < 60 && pixel[2] < 60
    }
}

private extension VC.EnvironmentConstants {
    static let hostedFallbackTest = Self(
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
