//
//  IntroMemory.swift
//  AdaptyRecipes-SwiftUI
//

import Foundation

/// Remembers the finished intro and the answers for each key and placement.
/// After you change the key, the app shows the intro again.
struct IntroMemory: @unchecked Sendable {
    private let defaults: UserDefaults
    private let prefix: String

    init(defaults: UserDefaults = .standard, scope: String) {
        self.defaults = defaults
        prefix = "demo.\(scope)"
    }

    init(settings: DemoSettings) {
        self.init(scope: Self.scope(for: settings))
    }

    static func scope(for settings: DemoSettings) -> String {
        "\(settings.publicKey.suffix(12)).\(settings.introPlacementId)"
    }

    var isIntroFinished: Bool {
        get { defaults.bool(forKey: prefix + ".finished") }
        nonmutating set { defaults.set(newValue, forKey: prefix + ".finished") }
    }

    var answers: QuizAnswers? {
        get {
            defaults.data(forKey: prefix + ".answers")
                .flatMap { try? JSONDecoder().decode(QuizAnswers.self, from: $0) }
        }
        nonmutating set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: prefix + ".answers")
        }
    }
}
