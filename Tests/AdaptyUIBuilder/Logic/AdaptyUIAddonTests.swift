//
//  AdaptyUIAddonTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@testable import AdaptyUIBuilder
import Foundation
import SwiftUI
import Testing

@Suite(
    "AdaptyUIBuilder Tests",
    .component("AdaptyUIBuilder"),
    .epic("Custom Element"),
    .feature("Addons"),
    .risk(.critical),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic)
)
@MainActor
struct AdaptyUIAddonTests {
    // MARK: - Registration

    @Test("Registering the same instance again does nothing")
    func sameInstance() throws {
        let registry = AdaptyUIAddonsRegistry()
        let addon = Addon(["lottie"])
        try registry.register(addon)
        try registry.register(addon)
        #expect(registry.resolver(forType: "lottie") != nil)
    }

    @Test("A type of another addon rejects the whole addon")
    func overlappingTypes() throws {
        let registry = AdaptyUIAddonsRegistry()
        let first = Addon(["lottie"]), second = Addon(["rive", "lottie"])
        try registry.register(first)
        #expect(throws: AdaptyUIAddonError.customElementAlreadyRegistered(type: "lottie")) { try registry.register(second) }

        #expect(registry.resolver(forType: "rive") == nil)
        let model = AdaptyUICustomElementsViewModel(customElementsResolver: nil, addons: registry)
        #expect(try Self.view(model, "lottie") != nil)
        #expect(first.asked == ["lottie"])
        #expect(second.asked.isEmpty)
    }

    @Test("A format of another addon rejects the whole addon")
    func overlappingFormats() throws {
        let registry = AdaptyUIAddonsRegistry()
        try registry.register(Addon(["lottie"], formats: ["json"]))
        #expect(throws: AdaptyUIAddonError.dataAssetAlreadyRegistered(id: "json")) {
            try registry.register(Addon(["rive"], formats: ["riv", "json"]))
        }
        #expect(registry.resolver(forType: "rive") == nil)
        // Nothing of the rejected addon is kept, its other format included.
        try registry.register(Addon(["rive"], formats: ["riv"]))
    }

    @Test("A repeated type or format rejects the addon")
    func repeated() {
        let registry = AdaptyUIAddonsRegistry()
        #expect(throws: AdaptyUIAddonError.duplicateCustomElement(type: "a")) { try registry.register(Addon(["a", "a"])) }
        #expect(throws: AdaptyUIAddonError.duplicateDataAsset(id: "f")) { try registry.register(Addon(["a"], formats: ["f", "f"])) }
        #expect(registry.resolver(forType: "a") == nil)
    }

    @Test("A version of the contract that the SDK does not support rejects the addon", arguments: [0, 2])
    func unsupportedContractVersion(version: Int) throws {
        let registry = AdaptyUIAddonsRegistry()
        #expect(throws: AdaptyUIAddonError.unsupportedContractVersion(version, supported: 1...1)) {
            try registry.register(Addon(["lottie"], contractVersion: version))
        }
        #expect(registry.resolver(forType: "lottie") == nil)
        // Nothing of the rejected addon is kept.
        try registry.register(Addon(["lottie"]))
    }

    // MARK: - Routing

    @Test("An addon owns its types, the app keeps the rest")
    func routing() throws {
        let registry = AdaptyUIAddonsRegistry()
        let app = CatchAll(), addon = Addon(["lottie"])
        let model = AdaptyUICustomElementsViewModel(customElementsResolver: app, addons: registry)

        // Before the registration the app serves everything.
        #expect(try Self.view(model, "lottie") != nil)
        #expect(app.asked == ["lottie"])

        // Registered after the flow was built.
        try registry.register(addon)
        #expect(try Self.view(model, "lottie") != nil)
        #expect(try Self.view(model, "rating") != nil)
        #expect(addon.asked == ["lottie"])
        #expect(app.asked == ["lottie", "rating"])
    }

    @Test("An element declined by the addon is not offered to the app")
    func declined() throws {
        let registry = AdaptyUIAddonsRegistry()
        let app = CatchAll(), addon = Addon(["lottie"], serves: false)
        try registry.register(addon)
        let model = AdaptyUICustomElementsViewModel(customElementsResolver: app, addons: registry)

        #expect(try Self.view(model, "lottie") == nil)
        #expect(addon.asked == ["lottie"])
        #expect(app.asked.isEmpty)
    }

    @Test("A resolver of an addon that is not registered works for the app")
    func resolverWithoutRegistration() throws {
        let addon = Addon(["lottie"])
        let resolver = try #require(addon.supportedCustomElements().first).resolver
        let model = AdaptyUICustomElementsViewModel(customElementsResolver: resolver, addons: AdaptyUIAddonsRegistry())
        #expect(try Self.view(model, "lottie") != nil)
        #expect(addon.asked == ["lottie"])
    }

    // MARK: - Assets loaded in advance

    @Test("Every remote data asset of the schema is collected, for the locale and both color schemes")
    func extractedAssets() throws {
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "assets": [
                { "type": "data", "id": "remote", "format": "f", "url": "https://x.test/remote" },
                { "type": "data", "id": "remote@dark", "format": "f", "url": "https://x.test/dark" },
                { "type": "data", "id": "local", "format": "f", "url": "https://x.test/default" },
                { "type": "data", "id": "inline", "format": "f", "value": "AAE=" },
                { "type": "data", "id": "unused", "format": "f", "url": "https://x.test/unused" },
                { "type": "future", "id": "future", "fallback_asset_id": "remote" },
                { "type": "color", "id": "paint", "value": "#FF0000FF" }
              ],
              "localizations": [{ "id": "en", "assets": [
                { "type": "data", "id": "local", "format": "f", "url": "https://x.test/en" }
              ] }],
              "templates": { "card": { "content": {
                "type": "custom", "custom_id": "in_template", "custom_type": "t", "assets": { "a": "local" }
              } } },
              "screens": { "main": { "content": { "type": "v_stack", "content": [
                { "type": "custom", "custom_id": "direct", "custom_type": "t", "assets": {
                  "a": "remote", "b": "inline", "c": "paint", "d": "missing", "e": { "var": "name" }, "f": "future"
                } },
                { "type": "#card" }
              ] } } }
            }
            """,
            configuration: .init(device: .phone)
        )
        let dataAssets = schema.extractUrlAssets(forLocaleId: "en").dataAssets
        #expect(Set(dataAssets.map { $0.url?.lastPathComponent }) == ["remote", "dark", "en", "unused"])
        #expect(dataAssets.count == 4)
    }

    @Test("The preview of a video is collected with the images, the video apart from them")
    func extractedImagesAndVideos() throws {
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "assets": [
                { "type": "image", "id": "image", "url": "https://x.test/image" },
                { "type": "image", "id": "inline", "value": "AAE=" },
                { "type": "video", "id": "video", "url": "https://x.test/video",
                  "image": { "type": "image", "url": "https://x.test/preview" } },
                { "type": "video", "id": "inline_preview", "url": "https://x.test/video2",
                  "image": { "type": "image", "value": "AAE=" } }
              ],
              "screens": { "main": { "content": { "type": "box" } } }
            }
            """,
            configuration: .init(device: .phone)
        )
        let (imageUrls, videoUrls, dataAssets) = schema.extractUrlAssets(forLocaleId: "en")
        #expect(Set(imageUrls.map(\.lastPathComponent)) == ["image", "preview"])
        #expect(Set(videoUrls.map(\.lastPathComponent)) == ["video", "video2"])
        #expect(dataAssets.isEmpty)
    }

    @Test("A schema without data assets has nothing to load")
    func nothingToExtract() throws {
        let schema = try AdaptyUISchema(
            from: #"{ "format": "5.2.0", "screens": { "main": { "content": { "type": "box" } } } }"#,
            configuration: .init(device: .phone)
        )
        #expect(schema.extractUrlAssets(forLocaleId: "en").dataAssets.isEmpty)
    }
}

// MARK: - Helpers

@MainActor
private final class Addon: AdaptyUIAddon, AdaptyUICustomElementsResolver {
    let contractVersion: Int
    private let types: [String]
    private let formats: [String]
    private let serves: Bool
    private(set) var asked: [String] = []

    init(_ types: [String], formats: [String] = [], serves: Bool = true, contractVersion: Int = 1) {
        self.contractVersion = contractVersion
        self.types = types
        self.formats = formats
        self.serves = serves
    }

    func supportedCustomElements() -> [AdaptyUIAddonCustomElementInfo] {
        types.map { .init(type: $0, resolver: self) }
    }

    func view(forType type: String, id _: String, context _: AdaptyUICustomElementContext) -> AnyView? {
        asked.append(type)
        return serves ? AnyView(Text(type)) : nil
    }

    func supportedDataAssets() -> [AdaptyUIAddonDataAssetInfo] {
        formats.map { .init(id: $0, caching: .sdk) }
    }
}

@MainActor
private final class CatchAll: AdaptyUICustomElementsResolver {
    private(set) var asked: [String] = []

    func view(forType type: String, id _: String, context _: AdaptyUICustomElementContext) -> AnyView? {
        asked.append(type)
        return AnyView(Text(type))
    }
}

private extension AdaptyUIAddonTests {
    static func view(_ model: AdaptyUICustomElementsViewModel, _ type: String) throws -> AnyView? {
        let (flow, element) = try flow()
        return model.view(forType: type, id: "id", context: AdaptyUIFlowCustomElementContext(
            element: element,
            screen: AdaptyUIScreenInstanceKey.defaultValue,
            colorScheme: .light,
            showsDebugPlaceholders: false,
            stateRevision: 0,
            assetsViewModel: flow.assetsViewModel,
            stateViewModel: flow.stateViewModel,
            productsViewModel: flow.productsViewModel,
            tagResolverViewModel: flow.tagResolverViewModel
        ))
    }

    static func flow() throws -> (AdaptyUIBuilder.FlowConfiguration, VC.CustomElement) {
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "screens": { "main": { "content": { "type": "custom", "custom_id": "id", "custom_type": "t" } } }
            }
            """,
            configuration: .init(device: .phone)
        )
        let configuration = try AdaptyUIConfiguration(
            from: schema,
            id: "addon-test",
            withLocaleId: "en",
            environment: .init(
                sdkVersion: "test", osName: "test", osVersion: "test", deviceModel: "test",
                appBundleId: nil, appVersion: nil, appBuild: nil, appCurrentLocale: nil,
                userLocales: [], userUses24HourClock: true,
                flow: .init(placementId: "test", variationId: "test", variationName: nil, abTestName: "test", name: "test", products: [])
            )
        )
        let screen = try #require(configuration.screens["main"])
        guard case let .custom(element, _) = screen.poolElements[screen.content] else {
            throw CocoaError(.coderInvalidValue)
        }
        let flow = AdaptyUIBuilder.FlowConfiguration(
            logId: "addon-test",
            viewConfiguration: configuration,
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil
        )
        return (flow, element)
    }
}

#endif
