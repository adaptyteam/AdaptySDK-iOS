@testable import AdaptyRecipes_SwiftUI
import Testing

/// The rules from AGENTS.md that DemoContent has to keep when someone rewrites it.
struct DemoContentTests {
    @Test func cardIdsAreUnique() {
        #expect(Set(DemoContent.items.map(\.id)).count == DemoContent.items.count)
    }

    @Test func goalIdsAreUnique() {
        #expect(Set(DemoContent.goals.map(\.id)).count == DemoContent.goals.count)
    }

    @Test func everyCardBelongsToAGoal() {
        let goals = Set(DemoContent.goals.map(\.id))
        #expect(DemoContent.items.allSatisfy { goals.contains($0.goalId) })
    }

    /// Whatever the user picks, the main screen has a card they can open.
    @Test func everyGoalHasAFreeCardForTheShortestTime() {
        let shortest = TestContent.shortestMinutes
        for goal in DemoContent.goals {
            #expect(
                DemoContent.items.contains { $0.goalId == goal.id && !$0.isPremium && $0.minutes <= shortest },
                "goal \(goal.id)"
            )
        }
    }

    @Test func everyCardTakesSomeTime() {
        #expect(DemoContent.items.allSatisfy { $0.minutes > TestContent.impossibleMinutes })
    }

    /// The quiz asks one question with three answers.
    @Test func thereAreThreeGoals() {
        #expect(DemoContent.goals.count == 3)
    }

    @Test func thereAre12To24Cards() {
        #expect((12 ... 24).contains(DemoContent.items.count))
    }

    @Test func textsAreFilledInBothLanguages() {
        let labels = [
            DemoContent.appName, DemoContent.itemOne, DemoContent.itemMany, DemoContent.allItemsTitle,
            DemoContent.detailsTitle, DemoContent.stepsTitle, DemoContent.offerTitle, DemoContent.offerSubtitle,
        ]
        let texts = labels + DemoContent.items.flatMap { [$0.title] + $0.details + $0.steps } + DemoContent.goals.map(\.title)
        #expect(texts.allSatisfy { !$0.en.isEmpty && !$0.zh.isEmpty })
    }
}

struct LocalizedTextTests {
    /// The app and the flow show the same language: the flow gets the locale the app chose.
    @Test(arguments: [
        (["zh-Hans-CN", "en-US"], "zh-Hans"),
        (["zh-Hant-TW"], "zh-Hans"),
        (["ja-JP", "zh-Hans-CN"], "en"),
        (["en-US"], "en"),
        ([String](), "en"),
    ])
    func flowGetsTheLanguageTheAppShows(preferred: [String], flowLocale: String) {
        #expect(LocalizedText.flowLocale(preferring: preferred) == flowLocale)
    }

    @Test func plainStringIsUsedForBothLanguages() {
        let text: LocalizedText = "Yoga"

        #expect(text.en == "Yoga")
        #expect(text.zh == "Yoga")
    }
}
