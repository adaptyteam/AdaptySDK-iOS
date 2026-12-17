//
//  DemoModels.swift
//  AdaptyRecipes-SwiftUI
//

import SwiftUI
import UIKit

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
    /// The accent for text and controls: the brand color, lighter in the dark appearance.
    static let accentForeground = Color(UIColor { traits in
        let shade = AccentShade.foreground(for: AccentShade.hex(of: UIColor(DemoContent.accentColor)), dark: traits.userInterfaceStyle == .dark)
        return UIColor(Color(hex: shade))
    })

    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// Keeps text in the accent color readable: a dark brand color gets lighter in the dark appearance.
enum AccentShade {
    /// The lightest dark background the accent text sits on: a grouped list cell.
    static let darkCell: UInt32 = 0x2C2C2E

    static func foreground(for hex: UInt32, dark: Bool) -> UInt32 {
        guard dark else { return hex }
        var shade = hex
        var amount = 0.0
        // Mixes in white until the text reaches the WCAG AA contrast on the dark cell background.
        while contrast(shade, darkCell) < 4.5, amount < 1 {
            amount += 0.05
            shade = mix(hex, with: 0xFFFFFF, amount: amount)
        }
        return shade
    }

    static func mix(_ hex: UInt32, with other: UInt32, amount: Double) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let a = Double((hex >> shift) & 0xFF), b = Double((other >> shift) & 0xFF)
            return UInt32((a + (b - a) * amount).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    /// The sRGB value of a color, as 0xRRGGBB.
    static func hex(of color: UIColor) -> UInt32 {
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func byte(_ value: CGFloat) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
        return byte(red) << 16 | byte(green) << 8 | byte(blue)
    }

    /// WCAG contrast ratio of two colors, from 1 to 21.
    static func contrast(_ first: UInt32, _ second: UInt32) -> Double {
        let (a, b) = (luminance(first), luminance(second))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    static func luminance(_ hex: UInt32) -> Double {
        func channel(_ shift: UInt32) -> Double {
            let value = Double((hex >> shift) & 0xFF) / 255
            return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }
}
