import Foundation
import Testing
@testable import NotchCore

@Suite struct UsageLineTests {
    @Test func readsTokensFromAssistantLine() throws {
        let line = UsageFixtures.assistant(
            id: "msg_1", request: "req_1", at: "2026-12-17T10:00:00.123Z")
        let parsed = try #require(UsageLine.parse(Data(line.utf8)))
        guard case let .tokens(entry) = parsed else {
            Issue.record("expected tokens, got \(parsed)")
            return
        }
        #expect(entry.key == "msg_1|req_1")
        #expect(entry.model == "claude-opus-5-5")
        #expect(entry.total == 100)
        #expect(entry.date == UsageFixtures.date("2026-12-17T10:00:00.123Z"))
    }

    @Test func readsLimitHitInsteadOfTokens() throws {
        let line = UsageFixtures.limit(
            at: "2026-12-10T06:39:00.000Z", window: "seven_day", resetsAt: 1_797_786_000)
        let parsed = try #require(UsageLine.parse(Data(line.utf8)))
        #expect(parsed == .limit(LimitHit(
            date: UsageFixtures.date("2026-12-10T06:39:00.000Z"), window: .sevenDay,
            resetsAt: Date(timeIntervalSince1970: 1_797_786_000))))
    }

    @Test(arguments: [
        UsageFixtures.user,
        "",
        "not json",
        // Cut mid-write: the marker is present but the JSON never closes.
        String(UsageFixtures.assistant(id: "m", at: "2026-12-17T10:00:00.000Z").prefix(200)),
        UsageFixtures.assistant(id: "m", at: "2026-12-17T10:00:00.000Z", model: "<synthetic>"),
        UsageFixtures.limit(at: "2026-12-17T10:00:00.000Z", window: "monthly", resetsAt: 1),
        UsageFixtures.assistant(id: "m", at: "yesterday"),
    ])
    func ignoresLinesWithoutUsableUsage(line: String) {
        #expect(UsageLine.parse(Data(line.utf8)) == nil)
    }

    @Test func ignoresMarkerInsideEscapedContent() {
        let line = #"{"type":"user","message":{"content":"\"type\":\"assistant\""},"#
            + #""timestamp":"2026-12-17T10:00:00.000Z"}"#
        #expect(UsageLine.parse(Data(line.utf8)) == nil)
    }

    @Test(arguments: [
        ("claude-opus-5-5", "Opus 5.5"),
        ("claude-sonnet-4-20250514", "Sonnet 4"),
        ("claude-haiku-5-5", "Haiku 5.5"),
        ("claude-mystery", "mystery"),
        ("claude-3-5-haiku-20241022", "3-5-haiku-20241022"),
        ("gpt-x", "gpt-x"),
    ])
    func shortensModelIds(id: String, expected: String) {
        #expect(ModelName.short(id) == expected)
    }
}
