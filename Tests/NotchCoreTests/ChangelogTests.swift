import Foundation
import Testing

@testable import NotchCore

struct ChangelogTests {
    private static let root = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func newestNamedReleaseIsTheAppVersion() throws {
        let version = try String(contentsOf: Self.root.appending(path: "VERSION"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(Changelog.releases.lazy.compactMap(\.version).first == version)
    }

    @Test func onlyTheTopReleaseMayLackAVersion() {
        #expect(Changelog.releases.dropFirst().allSatisfy { $0.version != nil })
    }

    @Test func versionsRunNewestFirst() {
        let versions = Changelog.releases.compactMap(\.version)
        for (newer, older) in zip(versions, versions.dropFirst()) {
            #expect(newer.compare(older, options: .numeric) == .orderedDescending,
                    "\(newer) is listed above \(older)")
        }
    }

    @Test func noReleaseIsEmptyAndNoPRIsListedTwice() {
        let numbers = Changelog.releases.flatMap(\.entries).compactMap(\.pullRequest)
        #expect(Set(numbers).count == numbers.count)
        for release in Changelog.releases {
            #expect(!release.entries.isEmpty, "\(release.version ?? "nil") has no entries")
        }
    }

    /// `scripts/bundle-app.sh` copies only `docs/images/{panel,banner}-*.png` into the app.
    @Test func everyScreenshotIsInDocsImagesAndGetsBundled() {
        let images = Self.root.appending(path: "docs/images")
        for case .screenshot(let name)? in Changelog.releases.flatMap(\.entries).map(\.media) {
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
