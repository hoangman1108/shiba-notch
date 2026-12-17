import Foundation
import Testing
@testable import NotchCore

struct HeaderDrinkTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return calendar
    }()

    @Test(arguments: [
        (0, 0, "beer-mug"),
        (8, 59, "beer-mug"),
        (9, 0, "matcha-cup"),
        (15, 59, "matcha-cup"),
        (16, 0, "beer-mug"),
        (23, 59, "beer-mug"),
    ])
    func matchaByDayBeerFromFourPMToNineAM(hour: Int, minute: Int, name: String) throws {
        let date = try #require(Self.calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 18, hour: hour, minute: minute)))
        #expect(HeaderDrink.sprite(at: date, calendar: Self.calendar).name == name)
    }
}
