import Foundation
import Testing
@testable import NotchCore

@Suite struct ShortAgeTests {
    @Test(arguments: [
        (0.0, "now"), (59.9, "now"), (60, "1m"), (3599, "59m"), (3600, "1h"),
        (86399, "23h"), (86400, "1d"), (-30, "now"),
    ])
    func formatsElapsed(seconds: TimeInterval, expected: String) {
        let start = Date(timeIntervalSince1970: 1_000_000)
        #expect(ShortAge.format(since: start, now: start + seconds) == expected)
    }
}
