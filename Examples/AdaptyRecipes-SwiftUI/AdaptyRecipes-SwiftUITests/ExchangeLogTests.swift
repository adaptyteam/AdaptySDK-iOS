@testable import AdaptyRecipes_SwiftUI
import Testing

@MainActor
struct ExchangeLogTests {
    @Test func newestEntryComesFirst() {
        let log = ExchangeLog()

        log.add(.fromFlow, "first")
        log.add(.toFlow, "second")

        #expect(log.entries.map(\.name) == ["second", "first"])
    }

    @Test func valuesAreSortedOnePerLine() {
        let log = ExchangeLog()

        log.add(.fromFlow, "quiz_completed", ["minutes": 15, "goal": "quick"])

        #expect(log.entries.first?.values == "goal: quick\nminutes: 15")
    }

    @Test func emptyValuesShowNothing() {
        let log = ExchangeLog()

        log.add(.fromFlow, "close", [:])

        #expect(log.entries.first?.values == nil)
    }

    @Test func keepsTheNewestHundredEntries() {
        let log = ExchangeLog()

        for index in 0 ..< 120 { log.add(.note, "\(index)") }

        #expect(log.entries.count == 100)
        #expect(log.entries.first?.name == "119")
        #expect(log.entries.last?.name == "20")
    }

    @Test func pickerValuesInARowAreKeptAsOneEntry() {
        let log = ExchangeLog()

        log.add(.toFlow, "minutes_picker", ["minutes": 15], coalesce: true)
        log.add(.toFlow, "minutes_picker", ["minutes": 20], coalesce: true)
        log.add(.toFlow, "minutes_picker", ["minutes": 25], coalesce: true)

        #expect(log.entries.count == 1)
        #expect(log.entries.first?.values == "minutes: 25")
    }

    @Test func otherEntriesAreNotMerged() {
        let log = ExchangeLog()

        log.add(.fromFlow, "quiz_completed", ["goal": "quick"])
        log.add(.fromFlow, "quiz_completed", ["goal": "family"])

        #expect(log.entries.count == 2)
    }

    @Test func pickerValueAfterAnotherEntryIsNotMerged() {
        let log = ExchangeLog()

        log.add(.fromFlow, "quiz_completed")
        log.add(.toFlow, "minutes_picker", ["minutes": 20], coalesce: true)
        log.add(.toFlow, "set_variables")
        log.add(.toFlow, "minutes_picker", ["minutes": 25], coalesce: true)

        #expect(log.entries.map(\.name) == ["minutes_picker", "set_variables", "minutes_picker", "quiz_completed"])
    }

    @Test func sameNameOfAnotherKindIsNotMerged() {
        let log = ExchangeLog()

        log.add(.fromFlow, "minutes_picker", coalesce: true)
        log.add(.toFlow, "minutes_picker", coalesce: true)

        #expect(log.entries.count == 2)
    }

    /// The Xcode console shows the same picker value as Data exchange: the last one.
    @Test func everyPickerValueReachesTheConsole() {
        let console = ConsoleLines()
        let log = ExchangeLog(console: { console.lines.append($0) })

        log.add(.toFlow, "minutes_picker", ["minutes": 15], coalesce: true)
        log.add(.toFlow, "minutes_picker", ["minutes": 20], coalesce: true)

        #expect(console.lines == ["[Exchange] toFlow minutes_picker minutes: 15", "[Exchange] toFlow minutes_picker minutes: 20"])
    }

    @Test func problemReachesTheConsole() {
        let console = ConsoleLines()
        let log = ExchangeLog(console: { console.lines.append($0) })

        log.problem("restore", "no connection")

        #expect(console.lines == ["[Exchange] problem restore no connection"])
    }

    @Test func problemKeepsItsMessage() {
        let log = ExchangeLog()

        log.problem("restore", "no connection")

        #expect(log.entries.first?.kind == .problem)
        #expect(log.entries.first?.name == "restore")
        #expect(log.entries.first?.values?.contains("no connection") == true)
    }
}
