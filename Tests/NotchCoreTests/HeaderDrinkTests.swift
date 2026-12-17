import Foundation
import Testing
@testable import NotchCore

struct HeaderDrinkTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return calendar
    }()

    private static func date(hour: Int, minute: Int) throws -> Date {
        try #require(calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 18, hour: hour, minute: minute)))
    }

    @Test(arguments: [
        (0, 0, "beer-mug"),
        (8, 59, "beer-mug"),
        (9, 0, "matcha-cup"),
        (15, 59, "matcha-cup"),
        (16, 0, "beer-mug"),
        (23, 59, "beer-mug"),
    ])
    func byDefaultBeerRunsFromFourPMToNineAM(hour: Int, minute: Int, name: String) throws {
        let date = try Self.date(hour: hour, minute: minute)
        #expect(HeaderDrink.sprite(at: date, calendar: Self.calendar).name == name)
    }

    @Test(arguments: [(17, false), (18, true), (21, true), (22, false), (3, false)])
    func aSameDayWindowEndsBeforeMidnight(hour: Int, isBeer: Bool) {
        #expect(HeaderDrink.isBeerHour(hour, from: 18, until: 22) == isBeer)
    }

    @Test(arguments: [0, 9, 23])
    func equalHoursMeanMatchaAllDay(hour: Int) {
        #expect(!HeaderDrink.isBeerHour(hour, from: 9, until: 9))
    }
}
