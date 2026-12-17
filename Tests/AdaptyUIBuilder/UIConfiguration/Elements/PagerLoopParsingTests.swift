@testable import AdaptyUIBuilder
import Foundation
import Testing

@Suite("Pager Loop Parsing", .tags(.codable))
struct PagerLoopParsingTests {
    @Test("Without loop the pager does not loop")
    func absent() throws {
        #expect(try pager(loop: nil).loop == false)
    }

    @Test("loop is read as given", arguments: [true, false])
    func present(value: Bool) throws {
        #expect(try pager(loop: value ? "true" : "false").loop == value)
    }

    @Test("Non-boolean loop fails decoding")
    func nonBooleanThrows() {
        #expect(throws: (any Error).self) { try pager(loop: "\"yes\"") }
    }

    private func pager(loop: String?) throws -> VC.Pager {
        let loopField = loop.map { "\"loop\": \($0)," } ?? ""
        let schema = try AdaptyUISchema(
            from: """
            {
              "format": "5.3.0",
              "screens": {
                "main": {
                  "content": {
                    "type": "pager",
                    \(loopField)
                    "content": [
                      { "type": "text", "string_id": "first" },
                      { "type": "text", "string_id": "second" }
                    ]
                  }
                }
              }
            }
            """,
            configuration: .init(device: .phone)
        )
        let configuration = try schema.extractUIConfiguration(
            id: "pager-loop-test",
            withLocaleId: "en",
            envoriment: .pagerLoopTest
        )
        let screen = try #require(configuration.screens["main"])
        guard case let .pager(pager, _) = screen.poolElements[screen.content] else {
            Issue.record("Expected root element to be a Pager")
            throw TestError.expectedPager
        }
        return pager
    }

    enum TestError: Error {
        case expectedPager
    }
}

private extension VC.EnvironmentConstants {
    static let pagerLoopTest = Self(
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
