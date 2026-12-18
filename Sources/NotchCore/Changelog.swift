import Foundation

/// What changed in ShibaNotch that a user can see, newest day first. Settings → What's new shows
/// it. A PR that changes the app adds its line to the top day, or a new day above it.
public enum Changelog {
    /// A picture under an entry. `screenshot` names a file in `docs/images`, which
    /// `scripts/bundle-app.sh` copies into the app's `Resources/WhatsNew`.
    public enum Media: Equatable, Sendable {
        case sprite(PixelSprite)
        case screenshot(String)
    }

    public struct Entry: Equatable, Sendable {
        public let text: String
        public let pullRequest: Int?
        public let media: Media?

        public init(_ text: String, pullRequest: Int? = nil, media: Media? = nil) {
            self.text = text
            self.pullRequest = pullRequest
            self.media = media
        }
    }

    public struct Day: Equatable, Sendable {
        /// `yyyy-MM-dd`, the day the PRs merged.
        public let isoDate: String
        public let entries: [Entry]

        public var date: Date? {
            try? Date(isoDate, strategy: Date.ISO8601FormatStyle(timeZone: .current)
                .year().month().day().dateSeparator(.dash))
        }
    }

    public static let repository = URL(string: "https://github.com/thuhoangle/shiba-notch")!

    public static func pullRequestURL(_ number: Int) -> URL {
        repository.appendingPathComponent("pull/\(number)")
    }

    public static let days: [Day] = [
        Day(isoDate: "2026-12-18", entries: [
            Entry("A chat moved to Claude Desktop locks in the notch, with buttons to open it "
                + "there or in Terminal; chats Desktop already resumed lock too.",
                  pullRequest: 33),
            Entry("Settings has a What's new tab listing these changes, with pictures.",
                  pullRequest: 34),
            Entry("Inbox cards for failing CI show a pixel chili, and tab counts fit their "
                + "text.", pullRequest: 32, media: .sprite(.chiliPepper)),
            Entry("The Agents tab is now Sessions; approvals and the PR badge take less "
                + "room.", pullRequest: 29,
                  media: .screenshot("panel-agents.png")),
        ]),
        Day(isoDate: "2026-12-17", entries: [
            Entry("Open a notch chat in Claude Desktop; buttons show hover hints.",
                  pullRequest: 28),
            Entry("Displays without a notch get a pill in the menu bar instead of a drawn "
                + "notch.", pullRequest: 27),
            Entry("Notch text fields take ⌘C, ⌘V, ⌘X, ⌘A and undo; paste or drop files into "
                + "a chat.", pullRequest: 26),
            Entry("One click on a notch text field starts typing.", pullRequest: 25),
            Entry("A new app icon, and a choice of menu bar icon in Settings.", pullRequest: 23),
            Entry("The Chat tab has Chat, Ask and Code modes and a project picker.",
                  pullRequest: 22, media: .screenshot("panel-chat-code.png")),
            Entry("Turns with no Before/After captures no longer show an empty row.",
                  pullRequest: 21),
            Entry("The shiba command lets agents send screenshots, notices and files.",
                  pullRequest: 20),
            Entry("The open notch uses less CPU and memory; Settings scroll when the screen "
                + "is short.", pullRequest: 19),
            Entry("Finished sessions get a martini or a lily, and the header pours a beer "
                + "after 4 pm.", pullRequest: 18, media: .sprite(.martiniOlive)),
            Entry("Deny an approval with a note, type an answer to a question, and attach "
                + "images to a reply.", pullRequest: 17,
                  media: .screenshot("banner-approval.png")),
            Entry("Attach images, PDFs and text files to a chat message.", pullRequest: 16),
            Entry("Settings → Agents connects and disconnects the Claude Code hooks.",
                  pullRequest: 15),
            Entry("The Chat tab: quick questions to Claude or Codex.", pullRequest: 14,
                  media: .screenshot("panel-chat.png")),
            Entry("Before/After captures of a session's local page.", pullRequest: 10),
            Entry("Sessions show their title instead of the folder name.", pullRequest: 9),
            Entry("A Changes view for each turn's diff, and Clean worktree for merged "
                + "sessions.", pullRequest: 6),
            Entry("First version: approvals, session status and open PRs in the notch.",
                  media: .screenshot("panel-inbox.png")),
        ]),
    ]
}
