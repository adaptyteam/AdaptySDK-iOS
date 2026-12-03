//
//  ProfileIntegrationEventsEncodingTests.swift
//  AdaptyTests
//

@testable import Adapty
import Foundation
import Testing

@Suite("Integration identifiers and attribution events coding")
struct ProfileIntegrationEventsEncodingTests {
    private func encode(_ event: Event) throws -> [String: Any] {
        let data = try JSONEncoder().encode(event)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("set_integration_identifiers matches the events schema")
    func integrationIdentifiers() throws {
        let identifiers: [AdaptyIntegrationIdentifier] = [.appsflyerId("af"), .init(key: "new_key", value: "x")]
        let event = Event.setIntegrationIdentifiers(.init(identifiers: identifiers))

        #expect(event.name == "set_integration_identifiers")
        let json = try encode(event)
        #expect(json.count == 1)
        #expect(json["identifiers"] as? [String: String] == ["appsflyer_id": "af", "new_key": "x"])
    }

    @Test("set_attribution_data matches the events schema")
    func attributionData() throws {
        let event = Event.setExternalAttributionData(.init(provider: .appleAds, attributionJson: #"{"a":1}"#))

        #expect(event.name == "set_attribution_data")
        let json = try encode(event)
        #expect(json.count == 2)
        #expect(json["source"] as? String == "apple_search_ads")
        #expect(json["attribution_json"] as? String == #"{"a":1}"#)
    }
}
