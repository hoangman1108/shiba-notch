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

@Suite struct TimeUntilTests {
    @Test(arguments: [
        (-5.0, "now"), (0.0, "now"), (1.0, "in 1m"), (3540.0, "in 59m"), (3600.0, "in 1h"),
        (4800.0, "in 1h 20m"), (11941.0, "in 3h 20m"), (86400.0, "in 1d"),
        (187_200.0, "in 2d 4h"),
    ] as [(TimeInterval, String)])
    func formatsCountdown(seconds: TimeInterval, expected: String) {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(TimeUntil.format(from: now, to: now + seconds) == expected)
    }
}
