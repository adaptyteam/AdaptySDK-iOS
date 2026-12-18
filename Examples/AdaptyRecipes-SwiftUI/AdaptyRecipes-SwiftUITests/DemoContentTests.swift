@testable import AdaptyRecipes_SwiftUI
import Testing
import UIKit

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

    /// With an offer flow, the premium cards of a goal are locked and open the offer.
    @Test func everyGoalHasTwoPremiumCards() {
        for goal in DemoContent.goals {
            #expect(DemoContent.items.filter { $0.goalId == goal.id && $0.isPremium }.count == 2, "goal \(goal.id)")
        }
    }

    /// The launch screen takes its color from the AccentColor asset: it has to match the app's color.
    @Test func launchScreenColorMatchesTheAccent() throws {
        let asset = try #require(UIColor(named: "AccentColor"), "AccentColor asset is missing")
        #expect(AccentShade.hex(of: asset) == AccentShade.hex(of: UIColor(DemoContent.accentColor)))
    }

    /// White text sits on the accent color: the big count, the titles, the launch screen.
    @Test func whiteTextIsReadableOnTheAccent() {
        #expect(AccentShade.contrast(AccentShade.hex(of: UIColor(DemoContent.accentColor)), 0xFFFFFF) >= 4.5)
    }

    /// Dark text sits on the offer banner.
    @Test func darkTextIsReadableOnTheOffer() {
        #expect(AccentShade.contrast(AccentShade.hex(of: UIColor(DemoContent.offerColor)), 0x000000) >= 4.5)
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
        // A text of spaces looks empty on screen.
        let blank = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        #expect(texts.allSatisfy { !blank($0.en) && !blank($0.zh) })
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

/// Text in the accent color stays readable in the dark appearance.
struct ReadableAccentTests {
    @Test func lightAppearanceKeepsTheBrandColor() {
        #expect(AccentShade.foreground(for: 0x0E7C4A, dark: false) == 0x0E7C4A)
    }

    @Test(arguments: [UInt32(0x0E7C4A), 0x000000, 0x1A237E, 0x7B1FA2, 0xFFD84D])
    func darkAppearanceReachesTextContrastOnGroupedCells(hex: UInt32) {
        let shade = AccentShade.foreground(for: hex, dark: true)
        // Links sit on the dark grouped cell color, which is lighter than black.
        #expect(AccentShade.contrast(shade, AccentShade.darkCell) >= 4.5)
    }

    @Test func lightColorIsLeftAloneInTheDark() {
        #expect(AccentShade.foreground(for: 0xFFD84D, dark: true) == 0xFFD84D)
    }
}

/// Muted text, like the minutes and the lock, stays readable on a projector.
struct MutedTextTests {
    @Test func lightAppearanceUsesTheDarkMutedColor() {
        let light = UIColor.mutedForeground.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        #expect(AccentShade.hex(of: light) == 0x4D5852)
    }

    /// The cards are filled with the accent at 10% over white, a little darker than white.
    @Test func lightMutedTextIsReadableOnWhiteAndOnTheCards() {
        let card = AccentShade.mix(AccentShade.hex(of: UIColor(DemoContent.accentColor)), with: 0xFFFFFF, amount: 0.9)
        #expect(AccentShade.contrast(AccentShade.mutedLight, 0xFFFFFF) >= 4.5)
        #expect(AccentShade.contrast(AccentShade.mutedLight, card) >= 4.5)
    }

    @Test func darkAppearanceKeepsTheSystemSecondaryColor() {
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        #expect(UIColor.mutedForeground.resolvedColor(with: dark) == UIColor.secondaryLabel.resolvedColor(with: dark))
    }
}
