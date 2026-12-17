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
        #expect(text.contains("intro"))
        #expect(text.contains("Flow Builder"))
    }
}
