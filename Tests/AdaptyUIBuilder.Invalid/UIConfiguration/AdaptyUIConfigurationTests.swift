//
//  AdaptyUIConfigurationTests.swift
//  AdaptyTest
//
//  Created by Aleksei Valiano on 06.02.2026.
//

@testable import AdaptyUIBuilder
import Foundation
import Testing

@Suite(.tags(.logic))
struct AdaptyUIConfigurationTests {}

private extension AdaptyUIConfigurationTests {
    @Test("localization flattens element tree into pool")
    func localizeFlattensElementTreeIntoPool() throws {
        let schema = try AdaptyUISchema(from: """
        {
          "format": "4.8.0",
          "screens": {
            "main": {
              "content": {
                "type": "v_stack",
                "content": [
                  {
                    "type": "text",
                    "string_id": "title"
                  },
                  {
                    "type": "button",
                    "action": [],
                    "content": {
                      "type": "text",
                      "string_id": "button"
                    }
                  }
                ]
              }
            }
          },
          "navigators": {
            "default": {
              "order": 0,
              "content": {
                "type": "screen_holder"
              }
            }
          }
        }
        """, configuration: .init(device: .phone))

        let configuration = try AdaptyUIConfiguration(
            from: schema,
            id: "test",
            withLocaleId: "en",
            environment: .test
        )

        let screen = try #require(configuration.screens["main"])
        try #require(screen.poolElements.count == 4)
        try #require(screen.content == 3)

        guard case let .stack(stack, _) = screen.poolElements[screen.content] else {
            Issue.record("Expected root element to be a stack")
            return
        }
        try #require(stack.items.count == 2)
        guard case .element(0) = stack.items[0], case .element(2) = stack.items[1] else {
            Issue.record("Expected stack items to reference pool elements 0 and 2")
            return
        }

        guard case let .button(button, _) = screen.poolElements[2] else {
            Issue.record("Expected third pool element to be a button")
            return
        }
        #expect(button.content == 1)

        let navigator = try #require(configuration.navigators["default"])
        try #require(navigator.poolElements.count == 1)
        guard case .screenHolder = navigator.poolElements[0] else {
            Issue.record("Expected the navigator to contain a screen holder")
            return
        }
        #expect(navigator.content == 0)
    }
}

private extension VC.EnvironmentInfo {
    static let test = Self(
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
