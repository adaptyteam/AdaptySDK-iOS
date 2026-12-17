@testable import AdaptyRecipes_SwiftUI
import Foundation
import Testing

struct DemoSettingsTests {
    @Test(arguments: [
        ("", DemoSettings.Connection.notConfigured),
        ("   \n", .notConfigured),
        ("public_live_short", .invalidKey),
        ("public_live_" + String(repeating: "a", count: 28), .invalidKey),
        ("secret_live_" + String(repeating: "a", count: 30), .invalidKey),
        ("public_live_" + String(repeating: "a", count: 29), .ready),
    ])
    func classifiesTheKey(key: String, connection: DemoSettings.Connection) {
        #expect(DemoSettings.test(key: key).connection == connection)
    }

    @Test func trimsPlacementIds() {
        let settings = DemoSettings(publicKey: "", introPlacementId: " intro\n", offerPlacementId: "  ", accessLevelId: "premium", useChinaCluster: false)

        #expect(settings.introPlacementId == "intro")
        #expect(!settings.hasOffer)
    }

    @Test func trimsTheAccessLevelId() {
        let settings = DemoSettings(publicKey: "", introPlacementId: "intro", offerPlacementId: "", accessLevelId: " premium\n", useChinaCluster: false)

        #expect(settings.accessLevelId == "premium")
    }

    /// The profile lists access levels by their SDK id, such as `premium`, not by the dashboard UUID.
    @Test func appSettingsUseTheSdkIdOfTheAccessLevel() {
        let id = DemoSettings.app.accessLevelId
        #expect(!id.isEmpty)
        #expect(UUID(uuidString: id) == nil)
    }

    /// The app may hold no key or a public one, never a secret or a malformed one.
    @Test func appSettingsHoldNoKeyOrAPublicOne() {
        #expect(DemoSettings.app.connection != .invalidKey)
    }
}
