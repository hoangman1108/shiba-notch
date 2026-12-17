import Foundation

/// The drink beside the header's dachshund: iced matcha from 9 am, a beer from 4 pm until 9 am,
/// in local time.
public enum HeaderDrink {
    public static func sprite(at date: Date, calendar: Calendar = .current) -> PixelSprite {
        let hour = calendar.component(.hour, from: date)
        return (9..<16).contains(hour) ? .matchaCup : .beerMug
    }
}
