import Foundation
import Testing

@testable import NotchCore

struct ChangelogTests {
    @Test func everyDayParsesAndRunsNewestFirst() throws {
        let dates = try Changelog.days.map { try #require($0.date, "bad date \($0.isoDate)") }
        #expect(!dates.isEmpty)
        for (newer, older) in zip(dates, dates.dropFirst()) {
            #expect(newer > older)
        }
    }

    @Test func noDayIsEmptyAndNoPRIsListedTwice() {
        let numbers = Changelog.days.flatMap(\.entries).compactMap(\.pullRequest)
        #expect(Set(numbers).count == numbers.count)
        for day in Changelog.days {
            #expect(!day.entries.isEmpty, "\(day.isoDate) has no entries")
        }
    }

    @Test func malformedDateGivesNil() {
        #expect(Changelog.Day(isoDate: "2026-13-40", entries: []).date == nil)
        #expect(Changelog.Day(isoDate: "18/12/2026", entries: []).date == nil)
    }

    /// `scripts/bundle-app.sh` copies only `docs/images/{panel,banner}-*.png` into the app.
    @Test func everyScreenshotIsInDocsImagesAndGetsBundled() {
        let images = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "docs/images")
        for case .screenshot(let name)? in Changelog.days.flatMap(\.entries).map(\.media) {
            #expect(FileManager.default.fileExists(atPath: images.appending(path: name).path),
                    "\(name) is not in docs/images")
            #expect((name.hasPrefix("panel-") || name.hasPrefix("banner-"))
                && name.hasSuffix(".png"), "\(name) is not copied by bundle-app.sh")
        }
    }

    @Test func pullRequestURLPointsAtTheRepository() {
        #expect(Changelog.pullRequestURL(32).absoluteString
            == "https://github.com/thuhoangle/shiba-notch/pull/32")
    }
}
