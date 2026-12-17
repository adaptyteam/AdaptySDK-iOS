@testable import AdaptyRecipes_SwiftUI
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
