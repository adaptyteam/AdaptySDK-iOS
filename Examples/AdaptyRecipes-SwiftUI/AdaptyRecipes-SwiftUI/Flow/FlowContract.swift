//
//  FlowContract.swift
//  AdaptyRecipes-SwiftUI
//
//  The names that the flow and the app agree on. They are case-sensitive.
//  If a name in the flow differs from a name here, the value is ignored.
//

import Foundation

enum FlowContract {
    /// Flow -> app. The custom action that the flow runs after the last question.
    enum QuizCompleted {
        static let actionId = "quiz_completed"
        /// String: the `id` of a goal from `DemoContent.goals`.
        static let goal = "goal"
        /// Number: the time limit. Optional.
        static let minutes = "minutes"

        static func answers(from arguments: [String: any Sendable]?) -> QuizAnswers {
            QuizAnswers(
                goalId: arguments?[goal] as? String,
                minutes: arguments?[minutes].flatMap(number)
            )
        }

        private static func number(_ value: any Sendable) -> Int? {
            switch value {
            case let value as Int: value
            case let value as Double where value.isFinite && abs(value) < 100_000: Int(value.rounded())
            case let value as String: Int(value)
            default: nil
            }
        }
    }

    /// App -> flow. The answer to `quiz_completed`. In the flow, both variables are "Set by the app".
    enum PlanReady {
        /// Number: how many cards fit the answers.
        static let matchCount = "match_count"
        /// Boolean: the loading screen waits for it with an "On app value" trigger.
        static let isReady = "plan_ready"

        /// The trigger works only on the screen that is already open.
        /// The pause lets the flow open the loading screen first.
        static let delay: Duration = .milliseconds(1500)
    }

    /// A native view inside the flow. It sends `minutes` to the flow on every change.
    enum MinutesPicker {
        static let elementType = "minutes_picker"
        static let value = "minutes"
        static let options = Array(stride(from: 10, through: 60, by: 5))
        static let initial = 15
    }
}
