@testable import AdaptyRecipes_SwiftUI
import Testing

struct FlowContractTests {
    typealias Quiz = FlowContract.QuizCompleted

    @Test func readsTheGoalAndTheMinutes() {
        #expect(Quiz.answers(from: ["goal": "quick", "minutes": 15]) == QuizAnswers(goalId: "quick", minutes: 15))
    }

    @Test(arguments: [
        (15.0 as any Sendable, 15 as Int?),
        (15.4 as any Sendable, 15),
        ("20" as any Sendable, 20),
        (Double.nan as any Sendable, nil),
        (Double.infinity as any Sendable, nil),
        (true as any Sendable, nil),
        ("twenty" as any Sendable, nil),
    ])
    func readsMinutesSentAsAnyType(value: any Sendable, expected: Int?) {
        #expect(Quiz.answers(from: ["minutes": value]).minutes == expected)
    }

    @Test func missingArgumentsGiveEmptyAnswers() {
        #expect(Quiz.answers(from: nil) == QuizAnswers())
        #expect(Quiz.answers(from: ["goal": 3]).goalId == nil)
    }

    @Test func replyCarriesEveryValueTheFlowWaitsFor() {
        let selection = Selection(answers: QuizAnswers(goalId: "quick", minutes: 15))

        let values = FlowContract.PlanReady.values(for: selection, isPremium: true)

        #expect(values["match_count"] as? Int == selection.items.count)
        #expect(values["plan_ready"] as? Bool == true)
        #expect(values["minutes_applied"] as? Bool == true)
        #expect(values["is_premium"] as? Bool == true)
        #expect(values.count == 4)
    }

    @Test func pickerOptionsIncludeTheInitialValue() {
        #expect(FlowContract.MinutesPicker.options.contains(FlowContract.MinutesPicker.initial))
        #expect(FlowContract.MinutesPicker.options == FlowContract.MinutesPicker.options.sorted())
    }
}
