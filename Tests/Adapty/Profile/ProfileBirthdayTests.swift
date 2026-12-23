@testable import Adapty
import Foundation
import Testing

@Suite("Profile birthday")
struct ProfileBirthdayTests {
    /// Around New Year the week-based year differs from the calendar one: in late December
    /// or in early January, depending on the region.
    @Test("Birthday is sent as the calendar date picked in the current time zone", arguments: [
        (1993, 12, 28, "1993-12-28"),
        (1993, 1, 2, "1993-01-02"),
        (1993, 6, 15, "1993-06-15"),
        (2000, 2, 29, "2000-02-29"),
    ])
    func calendarDate(year: Int, month: Int, day: Int, expected: String) throws {
        // The first and the last minute of the day: outside UTC one of them is another day there.
        for (hour, minute) in [(0, 0), (23, 59)] {
            let date = try #require(gregorianDate(year, month, day, hour, minute))
            let parameters = AdaptyProfileParameters.Builder().with(birthday: date).build()
            #expect(parameters.birthday == expected)
        }
    }

    @Test("Birthday is encoded into the request as the same string")
    func encoded() throws {
        let date = try #require(gregorianDate(1993, 12, 28))
        let parameters = AdaptyProfileParameters.Builder().with(birthday: date).build()
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(parameters)) as? [String: Any]
        #expect(object?["birthday"] as? String == "1993-12-28")
    }

    @Test("nil clears the birthday")
    func cleared() throws {
        let date = try #require(gregorianDate(1993, 12, 28))
        let parameters = AdaptyProfileParameters.Builder().with(birthday: date).with(birthday: nil).build()
        #expect(parameters.birthday == nil)
    }

    #if os(macOS)
    /// Runs in its own process: the region is process-wide and other tests depend on it.
    @Test("Birthday stays Gregorian with Latin digits in a region with another calendar and digits")
    func regionWithAnotherCalendar() async {
        await #expect(processExitsWith: .success) {
            UserDefaults.standard.setVolatileDomain(["AppleLocale": "fa_IR"], forName: UserDefaults.argumentDomain)
            try #require(Locale.current.identifier == "fa_IR")
            try #require(Calendar.current.identifier == .persian)

            let date = try #require(gregorianDate(1993, 12, 28))
            let parameters = AdaptyProfileParameters.Builder().with(birthday: date).build()
            #expect(parameters.birthday == "1993-12-28")
        }
    }
    #endif
}

private func gregorianDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date? {
    Calendar(identifier: .gregorian).date(
        from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
    )
}
