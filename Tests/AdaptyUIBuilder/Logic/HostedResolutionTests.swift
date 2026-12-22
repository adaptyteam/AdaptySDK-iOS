//
//  HostedResolutionTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) @testable import AdaptyUIBuilder
import SwiftUI
import Testing

/// Resolution precedence of custom elements: opt-in hosted lookup, then the global resolver
/// at lookup time, then unserved.
@Suite("Hosted custom element resolution", .serialized)
@MainActor
struct HostedResolutionTests {
    @Test("A hosted claim wins over the global resolver")
    func hostedClaimWins() throws {
        let global = CountingResolver(serves: true)
        try withGlobalResolver(global) {
            let fixture = try Fixture()
            let probe = LookupProbe(claims: true)
            let hosted = AdaptyUIHostedElements(lookup: probe.lookup)

            #expect(fixture.resolve(with: hosted).kind == .hosted)
            #expect(probe.lookups == 1)
            // The public witness has no view for a claimed type.
            #expect(hosted.view(forType: "rating", id: "hero", context: fixture.context) == nil)
            #expect(global.calls == 0)
            #expect(probe.factoryInvocations == 0)
        }
    }

    @Test("A hosted decline falls to the global resolver set at lookup time")
    func hostedDeclineFallsToGlobal() throws {
        try withGlobalResolver(nil) {
            let fixture = try Fixture()
            let hosted = AdaptyUIHostedElements(lookup: LookupProbe(claims: false).lookup)

            // The global resolver is registered after the flow configuration is built.
            let global = CountingResolver(serves: true)
            AdaptyUIBuilder.setCustomElementsResolver(global)

            #expect(fixture.resolve(with: hosted).kind == .ordinary)
            #expect(global.calls == 1)
            #expect(hosted.view(forType: "rating", id: "hero", context: fixture.context) != nil)
            #expect(global.calls == 2)
        }
    }

    @Test("Both declining leaves the element unserved")
    func bothDeclineIsUnserved() throws {
        let hosted = AdaptyUIHostedElements(lookup: LookupProbe(claims: false).lookup)
        let declining = CountingResolver(serves: false)
        try withGlobalResolver(declining) {
            let fixture = try Fixture()
            #expect(fixture.resolve(with: hosted).kind == .unserved)
            #expect(declining.calls == 1)
        }
        try withGlobalResolver(nil) {
            let fixture = try Fixture()
            #expect(fixture.resolve(with: hosted).kind == .unserved)
            #expect(fixture.resolve(with: nil).kind == .unserved)
        }
    }

    @Test("An ordinary per-view resolver still replaces the global one, also on decline")
    func ordinaryPerViewStillReplacesGlobal() throws {
        let global = CountingResolver(serves: true)
        try withGlobalResolver(global) {
            let fixture = try Fixture()

            let perView: [String: AdaptyUICustomElementBuilder] = ["other": .init { _, _, _ in Text("other") }]
            #expect(fixture.resolve(with: perView).kind == .unserved)
            #expect(global.calls == 0)

            #expect(fixture.resolve(with: nil).kind == .ordinary)
            #expect(global.calls == 1)
        }
    }

    @Test("A hosted resolver registered as the global one resolves once")
    func hostedResolverAsGlobalDoesNotRecurse() throws {
        let probe = LookupProbe(claims: false)
        let hosted = AdaptyUIHostedElements(lookup: probe.lookup)
        try withGlobalResolver(hosted) {
            let fixture = try Fixture()

            #expect(fixture.resolve(with: nil).kind == .unserved)
            #expect(probe.lookups == 1)
            #expect(hosted.view(forType: "rating", id: "hero", context: fixture.context) == nil)
            #expect(probe.lookups == 2)
        }

        // A foreign global resolver forwarding to the hosted one is a cycle too.
        try withGlobalResolver(ForwardingResolver(hosted)) {
            let fixture = try Fixture()
            #expect(fixture.resolve(with: hosted).kind == .unserved)
            #expect(probe.lookups == 3)
        }
    }

    @Test("Resolution looks up once and creates no renderer")
    func resolutionCreatesNoRenderer() throws {
        try withGlobalResolver(nil) {
            let fixture = try Fixture()
            let probe = LookupProbe(claims: true)
            let hosted = AdaptyUIHostedElements(lookup: probe.lookup)

            #expect(fixture.resolve(with: hosted).kind == .hosted)
            #expect(probe.lookups == 1)
            #expect(probe.factoryInvocations == 0)
        }
    }

    @Test("An existing dictionary resolver compiles and resolves as ordinary")
    func existingDictionaryResolverCompiles() throws {
        let dictionary: [String: AdaptyUICustomElementBuilder] = [
            "rating": .init { _, _, context in
                Text(context.isEnabled ? "enabled" : "disabled")
            },
        ]
        try withGlobalResolver(dictionary) {
            let fixture = try Fixture()
            let erased: any AdaptyUICustomElementsResolver = dictionary

            #expect(erased.view(forType: "rating", id: "hero", context: fixture.context) != nil)
            #expect(fixture.resolve(with: dictionary).kind == .ordinary)

            let hosted = AdaptyUIHostedElements(lookup: LookupProbe(claims: false).lookup)
            #expect(fixture.resolve(with: hosted).kind == .ordinary)

            #expect(fixture.context.isEnabled)
            #expect(try Fixture(isEnabled: false).context.isEnabled == false)
        }
    }
}

// MARK: - Helpers

@MainActor
private func withGlobalResolver(
    _ resolver: (any AdaptyUICustomElementsResolver)?,
    _ body: () throws -> Void
) rethrows {
    let saved = AdaptyUIBuilder.customElementsResolver
    AdaptyUIBuilder.setCustomElementsResolver(resolver)
    defer { AdaptyUIBuilder.setCustomElementsResolver(saved) }
    try body()
}

private enum ResolutionKind {
    case hosted, ordinary, unserved
}

private extension CustomElementResolution {
    var kind: ResolutionKind {
        switch self {
        case .hosted: .hosted
        case .ordinary: .ordinary
        case .unserved: .unserved
        }
    }
}

@MainActor
private final class LookupProbe {
    let claims: Bool
    private(set) var lookups = 0
    private(set) var factoryInvocations = 0

    init(claims: Bool) {
        self.claims = claims
    }

    var lookup: AdaptyHostedLookup {
        { [self] _, _ in
            lookups += 1
            guard claims else { return nil }
            return { [self] in
                factoryInvocations += 1
                return FakeRenderer()
            }
        }
    }
}

@MainActor
private final class CountingResolver: AdaptyUICustomElementsResolver {
    let serves: Bool
    private(set) var calls = 0

    init(serves: Bool) {
        self.serves = serves
    }

    func view(forType _: String, id _: String, context _: AdaptyUICustomElementContext) -> AnyView? {
        calls += 1
        return serves ? AnyView(Text("ordinary")) : nil
    }
}

@MainActor
private final class ForwardingResolver: AdaptyUICustomElementsResolver {
    let inner: AdaptyUIHostedElements

    init(_ inner: AdaptyUIHostedElements) {
        self.inner = inner
    }

    func view(forType type: String, id: String, context: AdaptyUICustomElementContext) -> AnyView? {
        inner.view(forType: type, id: id, context: context)
    }
}

@MainActor
private final class FakeRenderer: AdaptyHostedElementRenderer {
    func attached(_: any AdaptySlotAttachment, context _: AdaptyUICustomElementContext) {}
    func update(context _: AdaptyUICustomElementContext) {}
    func offer(_: AdaptySlotOffer) {}
    func disposed() {}
}

/// A flow configuration with one custom element, enough to build a real context.
@MainActor
private struct Fixture {
    let configuration: AdaptyUIBuilder.FlowConfiguration
    let context: AdaptyUICustomElementContext

    init(isEnabled: Bool = true) throws {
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
            id: "hosted-resolution-test",
            withLocaleId: "en",
            envoriment: .hostedResolutionTest
        )
        configuration = AdaptyUIBuilder.FlowConfiguration(
            logId: "hosted-resolution-test",
            viewConfiguration: viewConfiguration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil
        )
        let screen = try #require(viewConfiguration.screens["main"])
        context = AdaptyUICustomElementContext(
            element: VC.CustomElement(
                id: "hero",
                type: "rating",
                assets: nil,
                strings: nil,
                bindings: nil,
                payload: nil,
                fallback: nil
            ),
            screen: VS.ScreenInstance(
                id: "screen-instance",
                navigatorId: "root",
                configuration: screen,
                contextPath: ["Screens", "main"]
            ),
            colorScheme: .light,
            showsDebugPlaceholders: false,
            isEnabled: isEnabled,
            stateRevision: 0,
            assetsViewModel: configuration.assetsViewModel,
            stateViewModel: configuration.stateViewModel,
            productsViewModel: configuration.productsViewModel,
            tagResolverViewModel: configuration.tagResolverViewModel
        )
    }

    func resolve(with perView: (any AdaptyUICustomElementsResolver)?) -> CustomElementResolution {
        AdaptyUICustomElementsViewModel(customElementsResolver: perView)
            .resolveCustomElement(type: "rating", id: "hero", context: context)
    }
}

private extension VC.EnvironmentConstants {
    static let hostedResolutionTest = Self(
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
