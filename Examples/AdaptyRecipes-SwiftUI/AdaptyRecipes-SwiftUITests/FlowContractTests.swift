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
        (1e30 as any Sendable, nil),
        (100_000.0 as any Sendable, nil),
        (15.5 as any Sendable, 16),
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

    /// The flow applies the values only from a message of this type.
    @Test func setVariablesMessageCarriesTheValues() {
        let message = FlowContract.SetVariables.message(["is_premium": true])

        #expect(message["type"] as? String == "set_variables")
        #expect((message["values"] as? [String: any Sendable])?["is_premium"] as? Bool == true)
        #expect(message.count == 2)
    }

    /// AGENTS.md promises 10 to 60 minutes in steps of 5.
    @Test func pickerOffersTenToSixtyInStepsOfFive() {
        #expect(FlowContract.MinutesPicker.options == [10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60])
    }

    @Test func pickerOptionsIncludeTheInitialValue() {
        #expect(FlowContract.MinutesPicker.options.contains(FlowContract.MinutesPicker.initial))
    }

    @Test func pickerOptionsGoFromShortestToLongest() {
        #expect(FlowContract.MinutesPicker.options == FlowContract.MinutesPicker.options.sorted())
    }

    /// The flow finds the picker by this type, and AGENTS.md tells the agent to use it.
    @Test func pickerElementTypeIsMinutesPicker() {
        #expect(FlowContract.MinutesPicker.elementType == "minutes_picker")
    }

    /// The picker reads and sets the flow variable `minutes` (AGENTS.md).
    @Test func pickerVariableIsMinutes() {
        #expect(FlowContract.MinutesPicker.value == "minutes")
    }
}
