@testable import AdaptyRecipes_SwiftUI
import Testing

struct SelectionTests {
    @Test func limitsCardsToTheGoalAndTheTime() {
        let selection = Selection(answers: QuizAnswers(goalId: "quick", minutes: 15))

        #expect(selection.goal?.id == "quick")
        #expect(selection.minutes == 15)
        #expect(!selection.items.isEmpty)
        #expect(selection.items.allSatisfy { $0.goalId == "quick" && $0.minutes <= 15 })
    }

    @Test func withoutAnswersShowsEveryCard() {
        let selection = Selection(answers: nil)

        #expect(selection.items.count == DemoContent.items.count)
        #expect(selection.goal == nil)
        #expect(selection.minutes == nil)
    }

    @Test func unknownGoalShowsEveryCardThatFitsTheTime() {
        let selection = Selection(answers: QuizAnswers(goalId: "unknown", minutes: 20))

        #expect(selection.goal == nil)
        #expect(selection.items.map(\.id) == DemoContent.items.filter { $0.minutes <= 20 }.map(\.id))
    }

    @Test func goalWithoutTimeShowsAllItsCards() {
        let selection = Selection(answers: QuizAnswers(goalId: "family", minutes: nil))

        #expect(selection.items.count == DemoContent.items.filter { $0.goalId == "family" }.count)
        #expect(selection.minutes == nil)
    }

    @Test func dropsTheTimeLimitRatherThanShowNothing() {
        let selection = Selection(answers: QuizAnswers(goalId: "family", minutes: 1))

        #expect(selection.minutes == nil)
        #expect(selection.items.count == DemoContent.items.filter { $0.goalId == "family" }.count)
    }

    @Test func worksWithAnyContent() {
        let goals = [Goal(id: "run", title: "Run")]
        let items = [
            DemoItem(id: "a", emoji: "🏃", title: "A", minutes: 5, goalId: "run", details: [], steps: []),
            DemoItem(id: "b", emoji: "🏃", title: "B", minutes: 30, goalId: "run", details: [], steps: []),
            DemoItem(id: "c", emoji: "🧘", title: "C", minutes: 5, goalId: "calm", details: [], steps: []),
        ]

        let selection = Selection(answers: QuizAnswers(goalId: "run", minutes: 10), items: items, goals: goals)

        #expect(selection.items.map(\.id) == ["a"])
    }
}
