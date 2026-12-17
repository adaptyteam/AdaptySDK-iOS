@testable import AdaptyRecipes_SwiftUI
import Adapty
import Foundation
import Testing

struct BuilderFlowCheckTests {
    @Test func flowWithoutABuilderLayoutIsRejected() {
        #expect(throws: NotABuilderFlow(placementId: "intro")) {
            try NotABuilderFlow.check(hasViewConfiguration: false, placementId: "intro")
        }
    }

    @Test func builderFlowPasses() throws {
        try NotABuilderFlow.check(hasViewConfiguration: true, placementId: "intro")
    }

    @Test(arguments: ["en", "zh"])
    func errorSaysWhatToFixInBothLanguages(language: String) {
        let message = NotABuilderFlow(placementId: "intro").text
        let text = language == "zh" ? message.zh : message.en
        // Quoted, so the ID stands out from the sentence.
        #expect(text.contains("“intro”"))
        #expect(text.contains("Flow Builder"))
    }
}

struct AppLaunchTests {
    /// The tests run inside the app: with a real key it would otherwise start Adapty and open the quiz.
    @Test func testRunDoesNotStartAdapty() {
        #expect(!AppLaunch.startsAdapty(environment: ["XCTestConfigurationFilePath": "/tmp/x.xctestconfiguration"]))
    }

    @Test func normalLaunchStartsAdapty() {
        #expect(AppLaunch.startsAdapty(environment: [:]))
    }
}

/// What the app reads from the SDK's profile and purchase result.
struct SDKMappingTests {
    /// A profile with the SDK's JSON keys: `premium` is active, `old` is not.
    static func profile() throws -> AdaptyProfile {
        let json = """
        {
          "profile_id": "profile-1",
          "segment_hash": "segment",
          "paid_access_levels": {
            "premium": \(accessLevel(id: "premium", isActive: true)),
            "old": \(accessLevel(id: "old", isActive: false))
          }
        }
        """
        return try JSONDecoder().decode(AdaptyProfile.self, from: Data(json.utf8))
    }

    private static func accessLevel(id: String, isActive: Bool) -> String {
        """
        {"id": "\(id)", "is_active": \(isActive), "vendor_product_id": "demo.premium.yearly", "store": "app_store",
         "activated_at": 0, "is_lifetime": false, "will_renew": true, "is_in_grace_period": false, "is_refund": false}
        """
    }

    @Test func activeAccessLevelMeansPremium() throws {
        let snapshot = ProfileSnapshot(try Self.profile(), accessLevelId: "premium")

        #expect(snapshot == ProfileSnapshot(profileId: "profile-1", isPremium: true))
    }

    @Test func inactiveAccessLevelIsNotPremium() throws {
        #expect(!ProfileSnapshot(try Self.profile(), accessLevelId: "old").isPremium)
    }

    @Test func missingAccessLevelIsNotPremium() throws {
        #expect(!ProfileSnapshot(try Self.profile(), accessLevelId: "gold").isPremium)
    }

    /// `.success` needs a StoreKit `Transaction`, which tests cannot build.
    @Test func pendingPurchaseStaysPending() {
        guard case .pending = DemoStore.PurchaseOutcome(.pending, accessLevelId: "premium") else {
            Issue.record("expected pending")
            return
        }
    }

    @Test func cancelledPurchaseIsCancelled() {
        guard case .cancelled = DemoStore.PurchaseOutcome(.userCancelled, accessLevelId: "premium") else {
            Issue.record("expected cancelled")
            return
        }
    }
}
