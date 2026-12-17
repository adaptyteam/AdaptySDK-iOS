//
//  DemoModels.swift
//  AdaptyRecipes-SwiftUI
//

import SwiftUI

/// A text in English and Chinese. A plain string literal is used for both languages.
struct LocalizedText: ExpressibleByStringLiteral, Sendable {
    let en: String
    let zh: String

    init(en: String, zh: String) {
        self.en = en
        self.zh = zh
    }

    init(stringLiteral value: String) {
        self.init(en: value, zh: value)
    }

    var value: String {
        Self.isChinese ? zh : en
    }

    /// The locale the flow must use, so the flow and the app show the same language.
    static let flowLocale = flowLocale(preferring: Locale.preferredLanguages)

    /// Simplified Chinese when the first preferred language is any Chinese, English otherwise.
    static func flowLocale(preferring languages: [String]) -> String {
        languages.first?.hasPrefix("zh") == true ? "zh-Hans" : "en"
    }

    private static let isChinese = flowLocale == "zh-Hans"
}

extension Text {
    init(_ text: LocalizedText) {
        self.init(verbatim: text.value)
    }
}

/// An answer to the first quiz question. The flow sends its `id` as the `goal` argument.
struct Goal: Identifiable, Sendable {
    let id: String
    let title: LocalizedText
}

/// A card: a recipe here, a workout or a lesson in your app.
struct DemoItem: Identifiable, Sendable {
    let id: String
    let emoji: String
    let title: LocalizedText
    let minutes: Int
    let goalId: String
    var isPremium = false
    let details: [LocalizedText]
    let steps: [LocalizedText]
}

/// What the user answered in the quiz.
struct QuizAnswers: Codable, Equatable, Sendable {
    var goalId: String?
    var minutes: Int?
}

/// The cards that fit the answers.
struct Selection {
    let items: [DemoItem]
    /// `nil` if the time limit was not applied.
    let minutes: Int?
    /// `nil` if the goal is missing or unknown.
    let goal: Goal?

    init(answers: QuizAnswers?, items: [DemoItem] = DemoContent.items, goals: [Goal] = DemoContent.goals) {
        let goal = goals.first { $0.id == answers?.goalId }
        let forGoal = goal.map { goal in items.filter { $0.goalId == goal.id } } ?? items

        if let minutes = answers?.minutes {
            let fitting = forGoal.filter { $0.minutes <= minutes }
            // Never show zero: without a match, ignore the time limit.
            self.items = fitting.isEmpty ? forGoal : fitting
            self.minutes = fitting.isEmpty ? nil : minutes
        } else {
            self.items = forGoal
            self.minutes = nil
        }
        self.goal = goal
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
