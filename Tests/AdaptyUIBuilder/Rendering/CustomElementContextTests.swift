//
//  CustomElementContextTests.swift
//  AdaptyTests
//
//  The context of a custom element in a flow on a window.
//

#if canImport(UIKit)

@testable import AdaptyUIBuilder
import SwiftUI
import Testing
import UIKit

@Suite(
    "Custom Element Context",
    .component("AdaptyUIBuilder"),
    .epic("Custom Elements"),
    .feature("Context"),
    .risk(.normal),
    .owner("Aleksey Goncharov"),
    .layer(.unit),
    .tags(.logic),
    .serialized
)
@MainActor
struct CustomElementContextTests {
    private static var values: [Int32?] = []
    private static var appearances = 0

    /// Stores nothing but the context: SwiftUI has no other reason to evaluate it again.
    private struct ElementView: View {
        let context: any AdaptyUICustomElementContext

        var body: some View {
            CustomElementContextTests.values.append(context.variableValue(Int32.self, byKey: "count"))
            return Color.red
                .frame(width: 50, height: 50)
                .onFirstAppearOnScreen(in: context) { CustomElementContextTests.appearances += 1 }
        }
    }

    @available(iOS 16.0, macCatalyst 16.0, visionOS 1.0, *)
    @Test("A view that stores only the context is evaluated again when the state changes")
    func stateChange() async throws {
        Self.values = []
        Self.appearances = 0
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.3.0",
              "assets": [{ "type": "color", "id": "white", "value": "#FFFFFFFF" }],
              "navigators": { "default": { "background": "white", "order": 0, "content": { "type": "screen_holder" } } },
              "screens": { "main": { "content": {
                "type": "custom", "custom_id": "a", "custom_type": "t", "bindings": { "count": { "var": "count" } }
              } } },
              "scripts": [{ "type": "js", "content": "var count = 1; function handleSDKEvent(e) { if (e.payload.count) { count = e.payload.count; } else { SDK.openScreen({ type: 'main', instanceId: 'main', transitionId: 'none' }); } }" }]
            }
            """,
            configuration: .init(device: .phone)
        )
        let builder: [String: AdaptyUICustomElementBuilder] = ["t": .init { _, _, context in ElementView(context: context) }]
        let flow = try await AdaptyUIBuilder.getPaywallConfiguration(
            forSchema: schema,
            localeId: "en",
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil,
            customElementsResolver: builder
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        window.rootViewController = UIHostingController(
            rootView: AdaptyUIFlowView(flowConfiguration: flow, didReceiveError: { Issue.record($0) })
        )
        window.isHidden = false
        defer { window.isHidden = true }

        flow.sendAppMessage([:])
        try await Self.waitUntil { Self.values.last == 1 && Self.appearances == 1 }
        #expect(Self.values.last == 1)

        flow.sendAppMessage(["count": 2])
        try await Self.waitUntil { Self.values.last == 2 }
        #expect(Self.values.last == 2)
        #expect(Self.appearances == 1)
    }

    private static func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline, !condition() { try await Task.sleep(nanoseconds: 10_000_000) }
    }
}

#endif
