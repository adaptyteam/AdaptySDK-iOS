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
    // MARK: - Installation

    @Test("Installing the same instance again does nothing")
    func sameInstance() throws {
        let registry = AdaptyUIAddonsRegistry()
        let addon = Addon(["lottie"])
        try registry.install(addon)
        try registry.install(addon)
        #expect(registry.builder(forType: "lottie") != nil)
    }

    @Test("A type of another addon rejects the whole addon")
    func overlappingTypes() throws {
        let registry = AdaptyUIAddonsRegistry()
        let first = Addon(["lottie"]), second = Addon(["rive", "lottie"])
        try registry.install(first)
        #expect(throws: AdaptyUIAddonError.customElementAlreadyInstalled(type: "lottie")) { try registry.install(second) }

        #expect(registry.builder(forType: "rive") == nil)
        let model = AdaptyUICustomElementsViewModel(customElementsResolver: nil, addons: registry)
        #expect(try Self.view(model, "lottie") != nil)
        #expect(first.asked == ["lottie"])
        #expect(second.asked.isEmpty)
    }

    @Test("A repeated type or format rejects the addon")
    func repeated() {
        let registry = AdaptyUIAddonsRegistry()
        #expect(throws: AdaptyUIAddonError.duplicateCustomElement(type: "a")) { try registry.install(Addon(["a", "a"])) }
        #expect(throws: AdaptyUIAddonError.duplicateDataAsset(id: "f")) { try registry.install(Addon(["a"], formats: ["f", "f"])) }
        #expect(registry.builder(forType: "a") == nil)
    }

    // MARK: - Routing

    @Test("An addon owns its types, the app keeps the rest")
    func routing() throws {
        let registry = AdaptyUIAddonsRegistry()
        let app = CatchAll(), addon = Addon(["lottie"])
        let model = AdaptyUICustomElementsViewModel(customElementsResolver: app, addons: registry)

        // Before the installation the app serves everything.
        #expect(try Self.view(model, "lottie") != nil)
        #expect(app.asked == ["lottie"])

        // Installed after the flow was built.
        try registry.install(addon)
        #expect(try Self.view(model, "lottie") != nil)
        #expect(try Self.view(model, "rating") != nil)
        #expect(addon.asked == ["lottie"])
        #expect(app.asked == ["lottie", "rating"])
    }

    @Test("An element declined by the addon is not offered to the app")
    func declined() throws {
        let registry = AdaptyUIAddonsRegistry()
        let app = CatchAll(), addon = Addon(["lottie"], serves: false)
        try registry.install(addon)
        let model = AdaptyUICustomElementsViewModel(customElementsResolver: app, addons: registry)

        #expect(try Self.view(model, "lottie") == nil)
        #expect(addon.asked == ["lottie"])
        #expect(app.asked.isEmpty)
    }

    @Test("A builder of an addon works in the dictionary of the app")
    func builderInDictionary() throws {
        let addon = Addon(["lottie"])
        let resolver = Dictionary(uniqueKeysWithValues: addon.supportedCustomElements().map { ($0.type, $0.builder) })
        let model = AdaptyUICustomElementsViewModel(customElementsResolver: resolver, addons: AdaptyUIAddonsRegistry())
        #expect(try Self.view(model, "lottie") != nil)
        #expect(try Self.view(model, "rating") == nil)
        #expect(addon.asked == ["lottie"])
    }

    // MARK: - Fallback

    @Test("The substitute of an unserved element", arguments: [
        (#""fallback": { "type": "box" }, "fallback_asset_id": "picture""#, false, "element"),
        (#""fallback_asset_id": "picture""#, true, "image"),
        (#""fallback_asset_id": "movie""#, true, "video"),
        (#""fallback_asset_id": "paint""#, true, "placeholder"),
        (#""fallback_asset_id": "paint""#, false, "empty"),
        (#""fallback_asset_id": "missing""#, false, "empty"),
        (#""payload": "{}""#, true, "placeholder"),
        (#""payload": "{}""#, false, "empty"),
    ])
    func substitute(fields: String, placeholders: Bool, expected: String) throws {
        let (flow, element) = try Self.flow(fields: fields)
        let substitute = AdaptyUICustomElementSubstitute(
            for: element,
            assetsViewModel: flow.assetsViewModel,
            mode: .light,
            screen: AdaptyUIScreenInstanceKey.defaultValue,
            showsDebugPlaceholders: placeholders
        )
        let actual = switch substitute {
        case .element: "element"
        case let .image(image) where image.aspect == .fit: "image"
        case let .video(video) where video.aspect == .fit: "video"
        case .placeholder: "placeholder"
        case .empty: "empty"
        default: "wrong aspect"
        }
        #expect(actual == expected)
    }

    // MARK: - Assets loaded in advance

    @Test("Remote data assets are collected from every element, for the locale and both color schemes")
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
        let found = schema.extractRemoteDataAssets(forLocalId: "en")
            .map { "\($0.customId).\($0.key) \($0.asset.url?.lastPathComponent ?? "-")" }
        #expect(Set(found) == ["direct.a remote", "direct.a dark", "direct.f remote", "in_template.a en"])
        #expect(found.count == 4)
    }

    @Test("A schema without custom elements has nothing to load")
    func nothingToExtract() throws {
        let schema = try AdaptyUISchema(
            from: #"{ "format": "5.2.0", "screens": { "main": { "content": { "type": "box" } } } }"#,
            configuration: .init(device: .phone)
        )
        #expect(schema.extractRemoteDataAssets(forLocalId: "en").isEmpty)
    }
}

// MARK: - Helpers

@MainActor
private final class Addon: AdaptyUIAddon {
    private let types: [String]
    private let formats: [String]
    private let serves: Bool
    private(set) var asked: [String] = []

    init(_ types: [String], formats: [String] = [], serves: Bool = true) {
        self.types = types
        self.formats = formats
        self.serves = serves
    }

    func supportedCustomElements() -> [AdaptyUIAddonCustomElementInfo] {
        types.map { type in
            .init(type: type, builder: .init(optional: { [self] type, _, _ -> Text? in
                asked.append(type)
                return serves ? Text(type) : nil
            }))
        }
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
        let (flow, element) = try flow(fields: #""payload": "{}""#)
        return model.view(forType: type, id: "id", context: .init(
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

    static func flow(fields: String) throws -> (AdaptyUIBuilder.FlowConfiguration, VC.CustomElement) {
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "assets": [
                { "type": "image", "id": "picture", "url": "https://x.test/picture.png" },
                { "type": "video", "id": "movie", "url": "https://x.test/movie.mp4", "image": { "type": "image", "url": "https://x.test/movie.png" } },
                { "type": "color", "id": "paint", "value": "#FF0000FF" }
              ],
              "screens": { "main": { "content": { "type": "custom", "custom_id": "id", "custom_type": "t", \(fields) } } }
            }
            """,
            configuration: .init(device: .phone)
        )
        let configuration = try schema.extractUIConfiguration(
            id: "addon-test",
            withLocaleId: "en",
            envoriment: .init(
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
