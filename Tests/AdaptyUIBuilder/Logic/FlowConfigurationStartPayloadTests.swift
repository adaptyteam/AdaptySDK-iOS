//
//  FlowConfigurationStartPayloadTests.swift
//  AdaptyTests
//

#if canImport(UIKit)

@testable import AdaptyUIBuilder
import Foundation
import Testing

/// A configuration built straight from a schema hands `startPayload` to the flow
/// script in `SDKEnv.startPayload`, as the placement path of `AdaptyUI` does.
///
/// The script copies the payload while it is evaluated, so these tests also prove
/// that the payload is there before the script starts.
@Suite("Start payload of a configuration built from a schema")
@MainActor
struct FlowConfigurationStartPayloadTests {
    @Test("The flow script reads the start payload when it starts")
    func startPayload_reachesTheScript() async throws {
        let configuration = try await Self.configuration(startPayload: ["screen_name": "Paywall"])

        #expect(Self.startScreen(of: configuration) == #"startScreen: "Paywall""#)
    }

    @Test("Without a start payload the script finds none")
    func noStartPayload_isAbsentInTheScript() async throws {
        let configuration = try await Self.configuration()

        #expect(Self.startScreen(of: configuration) == #"startScreen: "no payload""#)
    }

    @Test("prepareForReuse starts the script again with the same payload")
    func prepareForReuse_keepsTheStartPayload() async throws {
        let configuration = try await Self.configuration(startPayload: ["screen_name": "Paywall"])
        let firstState = configuration.stateViewModel.stateHolder.current

        configuration.prepareForReuse()

        // The payload is read from a new script state, not from the first one.
        let isRestarted = configuration.stateViewModel.stateHolder.current !== firstState
        #expect(isRestarted)
        #expect(Self.startScreen(of: configuration) == #"startScreen: "Paywall""#)
    }
}

private extension FlowConfigurationStartPayloadTests {
    static func configuration(
        startPayload: [String: any Sendable]? = nil
    ) async throws -> AdaptyUIBuilder.FlowConfiguration {
        try await AdaptyUIBuilder.getPaywallConfiguration(
            forSchema: schema(),
            localeId: "en",
            products: [],
            tagResolver: nil,
            timerResolver: nil,
            assetsResolver: nil,
            startPayload: startPayload
        )
    }

    static func startScreen(of configuration: AdaptyUIBuilder.FlowConfiguration) -> String {
        configuration.stateViewModel.stateHolder.current.debug(path: "startScreen")
    }

    static func schema() throws -> AdaptyUISchema {
        try AdaptyUISchema(
            from: """
            {
              "format": "5.2.0",
              "screens": {
                "main": {
                  "content": {
                    "type": "custom",
                    "custom_id": "source",
                    "custom_type": "test"
                  }
                }
              },
              "scripts": [
                {
                  "type": "js",
                  "content": "globalThis.startScreen = 'startPayload' in SDKEnv ? SDKEnv.startPayload.screen_name : 'no payload';"
                }
              ]
            }
            """,
            configuration: .init(device: .phone)
        )
    }
}

#endif
