import Foundation

/// The drink beside the header's dachshund: a beer from `beerFrom` until `beerUntil` (whole
/// hours, local time, wrapping past midnight when `beerFrom` is later), iced matcha otherwise.
/// Equal hours mean matcha all day. Both hours are stored in UserDefaults under their keys, so
/// `defaults write dev.shiba.notch beerFromHour -int 18` changes them too.
public enum HeaderDrink {
    public static let beerFromKey = "beerFromHour"
    public static let beerUntilKey = "beerUntilHour"
    public static let defaultBeerFrom = 16
    public static let defaultBeerUntil = 9

    public static func sprite(
        at date: Date,
        beerFrom: Int = defaultBeerFrom,
        beerUntil: Int = defaultBeerUntil,
        calendar: Calendar = .current
    ) -> PixelSprite {
        let hour = calendar.component(.hour, from: date)
        return isBeerHour(hour, from: beerFrom, until: beerUntil) ? .beerMug : .matchaCup
    }

    static func isBeerHour(_ hour: Int, from: Int, until: Int) -> Bool {
        if from <= until { return (from..<until).contains(hour) }
        return hour >= from || hour < until
    }
}
