//
//  EventPriorityTests.swift
//  AdaptyTests
//

@testable import Adapty
import Foundation
import Testing

extension EventsTests {
    @Suite("Event priority")
    struct EventPriorityTests {
        @Test("attribution and integration events are high priority, others are not")
        func highPriority() {
            let high: [Event] = [
                .setIntegrationIdentifiers(.init(identifiers: [.appsflyerId("af")])),
                .setExternalAttributionData(.init(provider: .appleAds, attributionJson: "{}")),
            ]
            #expect(high.allSatisfy { $0.priority == .high })
            #expect(Event.appOpened.priority == .normal)
            #expect(Set(high.map(\.name)).isDisjoint(with: Event.defaultBlackList))
        }

        @Test("priority is sent to the backend as its rawValue", arguments: [
            (Event.setIntegrationIdentifiers(.init(identifiers: [])), 0),
            (Event.appOpened, 1),
            (Event.system(AdaptySDKMethodResponseParameters(methodName: .persistOnboardingVariationId)), 3),
        ])
        func priorityInJson(event: Event, expected: Int) async throws {
            let unpacked = await Event.Unpacked(
                event: event,
                userId: AdaptyUserId(profileId: "profile-priority", customerId: nil),
                environment: Environment.initialTestEnvironment.value
            )
            let packed = try Event.Packed(from: unpacked, counter: 0)
            let json = try #require(JSONSerialization.jsonObject(with: packed.data) as? [String: Any])
            #expect(json["priority"] as? Int == expected)
        }
    }
}
