@testable import AdaptyRecipes_SwiftUI
import Testing

struct SelectionTests {
    @Test func limitsCardsToTheGoalAndTheTime() {
        let goal = TestContent.goal
        let minutes = TestContent.shortestMinutes
        let selection = Selection(answers: QuizAnswers(goalId: goal, minutes: minutes))

        #expect(selection.goal?.id == goal)
        #expect(selection.minutes == minutes)
        #expect(!selection.items.isEmpty)
        #expect(selection.items.allSatisfy { $0.goalId == goal && $0.minutes <= minutes })
    }

    @Test func withoutAnswersShowsEveryCard() {
        let selection = Selection(answers: nil)

        #expect(selection.items.count == DemoContent.items.count)
        #expect(selection.goal == nil)
        #expect(selection.minutes == nil)
    }

    @Test func unknownGoalShowsEveryCardThatFitsTheTime() {
        let selection = Selection(answers: QuizAnswers(goalId: TestContent.unknownGoal, minutes: 20))

        #expect(selection.goal == nil)
        #expect(selection.items.map(\.id) == DemoContent.items.filter { $0.minutes <= 20 }.map(\.id))
    }

    @Test func goalWithoutTimeShowsAllItsCards() {
        let goal = TestContent.otherGoal
        let selection = Selection(answers: QuizAnswers(goalId: goal, minutes: nil))

        #expect(!selection.items.isEmpty)
        #expect(selection.items.map(\.id) == TestContent.items(of: goal).map(\.id))
        #expect(selection.minutes == nil)
    }

    @Test func dropsTheTimeLimitRatherThanShowNothing() {
        let goal = TestContent.otherGoal
        let selection = Selection(answers: QuizAnswers(goalId: goal, minutes: TestContent.impossibleMinutes))

        #expect(selection.minutes == nil)
        #expect(!selection.items.isEmpty)
        #expect(selection.items.map(\.id) == TestContent.items(of: goal).map(\.id))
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
