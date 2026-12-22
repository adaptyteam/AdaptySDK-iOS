//
//  HostedElementFallbackTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) @testable import AdaptyUIBuilder
import SwiftUI
import Testing
import UIKit

/// Surrender, authored fallback, readiness and the input gate of a hosted custom element.
@Suite("Hosted custom element fallback", .serialized)
@MainActor
struct HostedElementFallbackTests {
    @Test("Surrender is latched per occurrence: the authored fallback takes it, the other occurrence stays hosted")
    func surrenderIsLatchedPerOccurrence() async throws {
        try await withHarness(globalServesRating: true) { harness in
            harness.model.showsSide = true
            try await harness.waitUntil { harness.probe.renderers.count == 2 }
            let hero = try #require(harness.renderer("hero"))
            let side = try #require(harness.renderer("side"))
            let registry = harness.configuration.customElementsViewModel.hostedElements

            hero.attachment.surrender()
            #expect(registry.isSurrendered(try #require(hero.attachment.occurrence)))
            #expect(!registry.isSurrendered(try #require(side.attachment.occurrence)))
            #expect(hero.attachment.isRetired)
            #expect(hero.attachment.beginBinding(child: UIView()) == nil)
            #expect(!hero.attachment.send(["n": 1]))

            try await harness.waitUntil { harness.usable == ["cta:hero", "cta:side"] }
            try await harness.waitUntil { hero.events == ["attached", "disposed"] }
            #expect(side.events == ["attached"])
            #expect(!side.attachment.isRetired && side.attachment.container.window != nil)

            // Re-evaluating the bodies does not claim the occurrence again; a repeat is a no-op.
            harness.configuration.customElementsViewModel.objectWillChange.send()
            hero.attachment.surrender()
            await harness.settle()
            #expect(harness.probe.renderers.count == 2)
            #expect(hero.events == ["attached", "disposed"])

            // The latch outlives a non-terminal release; the other occurrence attaches again.
            harness.configuration.customElementsViewModel.releaseHostedElements()
            harness.model.shown = false
            await harness.settle()
            harness.model.shown = true
            try await harness.waitUntil { harness.probe.renderers.count == 3 }
            #expect(harness.probe.renderers[2].id == "side")
            try await harness.waitUntil { harness.usable == ["cta:hero", "cta:side"] }
        }
    }

    @Test("Surrender goes straight to the authored fallback: the global resolver is not asked")
    func surrenderGoesStraightToTheAuthoredFallback() async throws {
        try await withHarness(globalServesRating: true) { harness in
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))

            hero.attachment.surrender()
            try await harness.waitUntil { harness.usable == ["cta:hero"] }
            harness.configuration.customElementsViewModel.objectWillChange.send()
            harness.model.identity += 1
            await harness.settle()
            #expect(harness.usable == ["cta:hero"])
            #expect(harness.global.asked["rating:hero"] == nil)
            #expect(harness.global.asked["cta:hero", default: 0] > 0)
        }
    }

    @Test("A surrendered ready slot hands over to the authored fallback in one update")
    func surrenderShowsAuthoredFallbackInOneUpdate() async throws {
        try await withHarness { harness in
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            let content = ContentButton("content:hero")
            try harness.bindMounted(content, to: hero.attachment).submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
            try await harness.waitUntil { harness.usable == ["content:hero"] }

            hero.attachment.surrender()
            #expect(!hero.attachment.container.isGateOpen)
            // The fallback is in place in the same update: no frame without a usable subtree.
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

    @Test("A retired ready slot that stays mounted shows its fallback")
    func retiredReadySlotShowsFallback() async throws {
        try await withHarness { harness in
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            try harness.bindMounted(ContentButton("content:hero"), to: hero.attachment)
                .submitMeasuredSize(CGSize(width: 80, height: 40), forOffer: 0)
            try await harness.waitUntil { harness.usable == ["content:hero"] }

            hero.attachment.retire()
            try await harness.waitUntil { harness.usable == ["cta:hero"] }
            #expect(harness.probe.renderers.count == 1)
        }
    }

    @Test("The authored fallback stays until the first usable frame: mounted and at least 1 px wide")
    func fallbackShownUntilFirstUsableFrame() async throws {
        try await withHarness { harness in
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
        try await withHarness { harness in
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

    @Test("Exactly one accessible subtree: the fallback before readiness, the content after")
    func exactlyOneAccessibleSubtree() async throws {
        try await withHarness { harness in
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
        try await withHarness { harness in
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

    @Test("A first frame later than 3 s replaces the fallback on the same attachment")
    func lateFirstFrameReplacesTheFallback() async throws {
        try await withHarness { harness in
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.renderer("hero"))
            let attachment = hero.attachment
            let lease = try harness.bindMounted(ContentButton("content:hero"), to: attachment)
            lease.submitMeasuredSize(CGSize(width: 0, height: 20), forOffer: 0)

            try await Task.sleep(for: .milliseconds(3_200))
            await harness.settle()
            #expect(harness.usable == ["cta:hero"])
            #expect(hero.events == ["attached"])
            #expect(!attachment.isEnded)
            #expect(harness.renderer("hero")?.attachment === attachment)

            lease.submitMeasuredSize(CGSize(width: 120, height: 40), forOffer: 0)
            try await harness.waitUntil { harness.usable == ["content:hero"] }
            #expect(harness.view("cta:hero") == nil)
            #expect(harness.probe.renderers.count == 1)
            #expect(hero.events == ["attached"])
        }
    }

    @Test("The slot clips the adopted subtree on both axes")
    func clipsOnBothAxes() async throws {
        try await withHarness { harness in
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

    @Test("A renderer that surrenders in attached leaves the authored fallback; the factory never runs again")
    func failingRendererSurrendersToTheFallback() async throws {
        try await withHarness(globalServesRating: true, failingIds: ["hero"]) { harness in
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let hero = try #require(harness.probe.renderers.first)
            try await harness.waitUntil { harness.usable == ["cta:hero"] }
            try await harness.waitUntil { hero.events == ["attached", "disposed"] }

            harness.configuration.customElementsViewModel.objectWillChange.send()
            harness.model.identity += 1
            await harness.settle()
            #expect(harness.probe.renderers.count == 1)
            #expect(harness.usable == ["cta:hero"])
        }
    }

    @Test("A ready slot adopted again under a new view identity composes no fallback")
    func readySlotReadoptionShowsNoFallback() async throws {
        try await withHarness { harness in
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
        try await withHarness { harness in
            try await harness.waitUntil { harness.probe.renderers.count == 1 }
            let registry = harness.configuration.customElementsViewModel.hostedElements
            let occurrence = HostedElementOccurrence(screenInstanceId: "elsewhere", customType: "rating", customId: "hero")
            let attachment = registry.attach(
                occurrence,
                factory: harness.probe.factory,
                context: harness.fixture.context(for: harness.fixture.hero),
                hostWidth: 320
            )
            let renderer = try #require(harness.probe.renderers.last)
            attachment.surrender()
            #expect(registry.isSurrendered(occurrence))
            #expect(renderer.events == ["attached"])
            try await pollUntil { renderer.events == ["attached", "disposed"] }
            #expect(registry.peek(occurrence) == nil)
        }
    }
}

// MARK: - Harness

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

@MainActor
private final class HarnessModel: ObservableObject {
    @Published var shown = true
    @Published var showsHero = true
    @Published var showsSide = false
    @Published var showsBare = false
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

/// The global resolver: serves `cta` (the authored fallback of the fixture) and, when asked,
/// `rating` too. Counts what it was asked.
@MainActor
private final class OrdinaryResolver: AdaptyUICustomElementsResolver {
    let servesRating: Bool
    let markers: MarkerLog
    private(set) var asked: [String: Int] = [:]

    init(servesRating: Bool, markers: MarkerLog) {
        self.servesRating = servesRating
        self.markers = markers
    }

    func view(forType type: String, id: String, context _: AdaptyUICustomElementContext) -> AnyView? {
        asked["\(type):\(id)", default: 0] += 1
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
    let failingIds: Set<String>
    private(set) var events: [String] = []
    private(set) var slot: (any AdaptySlotAttachment)?

    var attachment: HostedSlotAttachment { slot as! HostedSlotAttachment }
    var id: String? { (slot as? HostedSlotAttachment)?.occurrence.customId }

    init(failingIds: Set<String>) {
        self.failingIds = failingIds
    }

    func attached(_ slot: any AdaptySlotAttachment, context _: AdaptyUICustomElementContext) {
        self.slot = slot
        events.append("attached")
        if let id, failingIds.contains(id) { slot.surrender() }
    }

    func update(context _: AdaptyUICustomElementContext) {}

    func offer(_: AdaptySlotOffer) {}

    func disposed() {
        events.append("disposed")
    }
}

@MainActor
private final class FactoryProbe {
    private(set) var renderers: [RecordingRenderer] = []
    var failingIds: Set<String> = []

    var factory: AdaptyHostedFactory {
        { [self] in
            let renderer = RecordingRenderer(failingIds: failingIds)
            renderers.append(renderer)
            return renderer
        }
    }
}

/// Runs `body` with a harness whose ordinary resolver is registered as the global one.
@MainActor
private func withHarness(
    globalServesRating: Bool = false,
    failingIds: Set<String> = [],
    _ body: (Harness) async throws -> Void
) async throws {
    let markers = MarkerLog()
    let global = OrdinaryResolver(servesRating: globalServesRating, markers: markers)
    try await withGlobalResolver(global) {
        try await body(Harness(global: global, markers: markers, failingIds: failingIds))
    }
}

/// A flow whose per-view resolver is a hosted composite claiming `rating`; the global resolver
/// serves the authored fallback (`cta`).
@MainActor
private final class Harness {
    let fixture: Fixture
    let probe = FactoryProbe()
    let global: OrdinaryResolver
    let markers: MarkerLog
    let model = HarnessModel()
    let window: UIWindow
    let controller: UIViewController

    var configuration: AdaptyUIBuilder.FlowConfiguration { fixture.configuration }

    init(global: OrdinaryResolver, markers: MarkerLog, failingIds: Set<String>) throws {
        self.global = global
        self.markers = markers
        let probe = probe
        probe.failingIds = failingIds
        fixture = try Fixture(resolver: AdaptyUIHostedElements { type, _ in
            type == "rating" ? probe.factory : nil
        })
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        controller = UIHostingController(rootView: HarnessRoot(model: model, fixture: fixture))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
    }

    deinit {
        MainActor.assumeIsolated { window.isHidden = true }
    }

    func renderer(_ id: String) -> RecordingRenderer? {
        probe.renderers.last { $0.id == id && !$0.attachment.isEnded }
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
            if model.shown {
                if model.showsHero {
                    AdaptyUICustomElementView(fixture.hero)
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
