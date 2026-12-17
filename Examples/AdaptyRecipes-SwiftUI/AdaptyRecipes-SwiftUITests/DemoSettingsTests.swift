@testable import AdaptyRecipes_SwiftUI
import Foundation
import Testing

struct DemoSettingsTests {
    @Test(arguments: [
        ("", DemoSettings.Connection.notConfigured),
        ("   \n", .notConfigured),
        ("public_live_short", .invalidKey),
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

struct IntroMemoryTests {
    @Test func remembersTheIntroAndTheAnswers() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let memory = IntroMemory(defaults: defaults, scope: "a")

        memory.isIntroFinished = true
        memory.answers = QuizAnswers(goalId: "quick", minutes: 20)

        let reopened = IntroMemory(defaults: defaults, scope: "a")
        #expect(reopened.isIntroFinished)
        #expect(reopened.answers == QuizAnswers(goalId: "quick", minutes: 20))
    }

    @Test func anotherKeyStartsFresh() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        IntroMemory(defaults: defaults, scope: "a").isIntroFinished = true

        let other = IntroMemory(defaults: defaults, scope: "b")

        #expect(!other.isIntroFinished)
        #expect(other.answers == nil)
    }

    @Test func scopeDependsOnTheKeyAndThePlacement() {
        let key = "public_live_" + String(repeating: "c", count: 30)
        let one = DemoSettings(publicKey: key, introPlacementId: "intro", offerPlacementId: "", accessLevelId: "premium", useChinaCluster: false)
        let two = DemoSettings(publicKey: key, introPlacementId: "intro_v2", offerPlacementId: "", accessLevelId: "premium", useChinaCluster: false)

        #expect(IntroMemory.scope(for: one) != IntroMemory.scope(for: two))

        let otherKey = DemoSettings(
            publicKey: "public_live_" + String(repeating: "d", count: 30), introPlacementId: "intro",
            offerPlacementId: "", accessLevelId: "premium", useChinaCluster: false
        )
        #expect(IntroMemory.scope(for: one) != IntroMemory.scope(for: otherKey))
    }
}
