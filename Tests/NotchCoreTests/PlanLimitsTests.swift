import Foundation
import Testing

@testable import NotchCore

struct PlanLimitsTests {
    private let now = Date(timeIntervalSince1970: 1_797_700_000)

    private func window(
        _ kind: LimitWindow.Kind, _ percent: Int, resetsIn: TimeInterval = 3600
    ) -> LimitWindow {
        LimitWindow(kind: kind, percent: percent, resetsAt: now.addingTimeInterval(resetsIn))
    }

    private func limits(
        _ agent: ChatAgent = .claude, fiveHour: LimitWindow? = nil, week: LimitWindow? = nil
    ) -> AgentLimits {
        AgentLimits(agent: agent, fiveHour: fiveHour, week: week, readAt: now)
    }

    @Test(arguments: [
        (0, LimitLevel.normal), (69, .normal), (70, .warning), (89, .warning), (90, .critical),
        (120, .critical),
    ])
    func levelStepsAt70And90(percent: Int, level: LimitLevel) {
        #expect(LimitLevel(percent: percent) == level)
    }

    @Test func aWindowPastItsResetIsDropped() {
        let read = limits(
            fiveHour: window(.fiveHour, 95, resetsIn: 0), week: window(.week, 40))
        #expect(read.current(at: now)?.windows.map(\.kind) == [.week])
        #expect(limits(week: window(.week, 95, resetsIn: -1)).current(at: now) == nil)
    }

    @Test func ringHasNoWindowWithoutLimits() {
        #expect(PlanLimits.ringWindow(in: [], running: [.claude]) == nil)
    }

    @Test func ringShowsTheFullestWindowOfARunningAgent() {
        let read = limits(fiveHour: window(.fiveHour, 30), week: window(.week, 82))
        let shown = PlanLimits.ringWindow(in: [read], running: [.claude])
        #expect(shown?.window.percent == 82)
    }

    @Test func kindsLeaveOutAWindowNoAgentReported() {
        let weekOnly = limits(.claude, week: window(.week, 67))
        let both = limits(.codex, fiveHour: window(.fiveHour, 10), week: window(.week, 4))
        #expect(PlanLimits.kinds(in: [weekOnly]) == [.week])
        #expect(PlanLimits.kinds(in: [weekOnly, both]) == [.week, .fiveHour])
        #expect(PlanLimits.kinds(in: []).isEmpty)
    }

    @Test func ringIgnoresAnAgentThatIsNotRunning() {
        let both = [
            limits(.claude, week: window(.week, 40)), limits(.codex, week: window(.week, 95)),
        ]
        #expect(PlanLimits.ringWindow(in: both, running: [.claude])?.window.percent == 40)
        #expect(PlanLimits.ringWindow(in: both, running: [.claude, .codex])?.agent == .codex)
        #expect(PlanLimits.ringWindow(in: [both[1]], running: [.claude]) == nil)
    }

    @Test func ringCountsEveryAgentWhileNoneRuns() {
        let both = [
            limits(.claude, week: window(.week, 40)), limits(.codex, week: window(.week, 95)),
        ]
        #expect(PlanLimits.ringWindow(in: both, running: [])?.agent == .codex)
    }

    @Test func alertWaitsForTheCriticalStep() {
        let near = [limits(week: window(.week, 89))]
        #expect(LimitAlert.next(in: near, announced: [], working: [:]) == nil)
    }

    @Test func alertShowsOnceNearAndOnceWhenReached() throws {
        let near = try #require(LimitAlert.next(
            in: [limits(week: window(.week, 91))], announced: [], working: [.claude: 2]))
        #expect(near.title == "91% used")
        #expect(near.scope == "Claude, this week")
        #expect(near.workingLabel == "2 agents working.")

        let later = [limits(week: window(.week, 96, resetsIn: 3602))]
        #expect(LimitAlert.next(in: later, announced: [near.key], working: [:]) == nil)

        let full = try #require(LimitAlert.next(
            in: [limits(week: window(.week, 100))], announced: [near.key], working: [:]))
        #expect(full.title == "Limit reached")
        #expect(full.workingLabel == nil)
    }

    @Test func readsOfOneWindowSecondsApartAreAnnouncedOnce() throws {
        // 30 s either side of half past the hour, where rounding to the hour would split them.
        let halfPast = Date(timeIntervalSince1970: 1_797_701_400)
        func read(_ offset: TimeInterval) -> [AgentLimits] {
            [limits(week: LimitWindow(
                kind: .week, percent: 92, resetsAt: halfPast.addingTimeInterval(offset)))]
        }
        let first = try #require(LimitAlert.next(in: read(-30), announced: [], working: [:]))
        #expect(LimitAlert.next(in: read(30), announced: [first.key], working: [:]) == nil)
    }

    @Test func theNextWindowIsAnnouncedAgain() throws {
        let first = try #require(LimitAlert.next(
            in: [limits(fiveHour: window(.fiveHour, 92))], announced: [], working: [:]))
        let next = [limits(fiveHour: window(.fiveHour, 92, resetsIn: 6 * 3600))]
        #expect(LimitAlert.next(in: next, announced: [first.key], working: [:]) != nil)
    }

    @Test func resetNamesTheDayOnlyWhenADayAway() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        func label(_ seconds: TimeInterval) -> String {
            LimitReset.label(
                Date(timeIntervalSince1970: 1_797_700_200 + seconds),
                now: Date(timeIntervalSince1970: 1_797_700_200),
                locale: Locale(identifier: "en_GB"), timeZone: utc)
        }
        #expect(label(3600) == "18:10")
        #expect(label(3 * 86400) == "Tue 17:10")
    }

    @Test func limitBannerYieldsToACompletionAndOutranksTheSimulatorOffer() {
        let alert = LimitAlert(agent: .claude, window: window(.week, 92), workingCount: 0)
        let offer = SimulatorShutdownOffer(
            booted: [SimDevice(udid: "A", name: "iPhone", runtime: "iOS 26", isBooted: true)],
            now: now)
        #expect(NotchBanner.current(
            approvals: [], completions: CompletionQueue(), alertsEnabled: true,
            limitAlert: alert, simulatorOffer: offer) == .limit(alert))
    }
}

struct PlanLimitsReaderTests {
    private let now = Date(timeIntervalSince1970: 1_797_700_000)

    private func parsed(_ line: Data) -> AgentLimits? {
        guard case .limits(let limits) = ClaudeLimitsReader.parse(line, now: now) else {
            return nil
        }
        return limits
    }

    private func claude(
        _ rateLimits: String, id: String = "plan-limits", available: Bool? = nil
    ) -> Data {
        let flag = available.map { #""rate_limits_available":\#($0),"# } ?? ""
        return Data(
            """
            {"type":"control_response","response":{"subtype":"success","request_id":"\(id)",\
            "response":{"subscription_type":"max",\(flag)"rate_limits":\(rateLimits)}}}
            """.utf8)
    }

    @Test func readsClaudesWindows() throws {
        let line = claude(
            """
            {"five_hour":{"utilization":12.9,"resets_at":"2026-12-19T20:00:00.123456+00:00"},\
            "seven_day":{"utilization":65,"resets_at":"2026-12-23T10:00:00+00:00"},"tangelo":null}
            """)
        let limits = try #require(parsed(line))
        #expect(limits.fiveHour?.percent == 12)
        #expect(limits.week?.percent == 65)
        #expect(limits.week?.resetsAt == Date(timeIntervalSince1970: 1_798_020_000))
    }

    @Test func claudeWithoutAFiveHourWindowKeepsTheWeek() throws {
        let line = claude(
            #"{"five_hour":null,"seven_day":{"utilization":65,"resets_at":"2026-12-23T10:00:00Z"}}"#)
        let limits = try #require(parsed(line))
        #expect(limits.fiveHour == nil)
        #expect(limits.week?.percent == 65)
    }

    @Test func claudeWithoutPlanLimitsReadsAsNone() {
        #expect(ClaudeLimitsReader.parse(claude("null"), now: now) == .noPlanLimits)
        #expect(ClaudeLimitsReader.parse(claude("{}"), now: now) == .noPlanLimits)
        #expect(ClaudeLimitsReader.parse(claude("null", available: false), now: now)
            == .noPlanLimits)
        let unknownRequest = Data(
            """
            {"type":"control_response","response":{"subtype":"error",\
            "request_id":"plan-limits","error":"Unknown request"}}
            """.utf8)
        #expect(ClaudeLimitsReader.parse(unknownRequest, now: now) == .noPlanLimits)
    }

    @Test func claudeThatCouldNotGetItsLimitsIsAFailedRead() {
        #expect(ClaudeLimitsReader.parse(claude("null", available: true), now: now)
            == .unavailable)
    }

    @Test func claudeEndingWithoutAReportThrows() async throws {
        let folder = FileManager.default.temporaryDirectory
        let stub = folder.appendingPathComponent("claude-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: stub) }
        try Data("#!/bin/sh\nexit 1\n".utf8).write(to: stub)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: stub.path)
        await #expect(throws: ClaudeLimitsError.noReport) {
            try await ClaudeLimitsReader.read(
                executable: stub.path, directory: folder, environment: [:])
        }
    }

    @Test func numbersOutOfRangeAreDropped() {
        let line = claude(
            #"{"seven_day":{"utilization":1e300,"resets_at":"2026-12-23T10:00:00Z"}}"#)
        #expect(ClaudeLimitsReader.parse(line, now: now) == .noPlanLimits)
        #expect(CodexLimitsReader.latest(in: Data(codexLine(percent: 1e300).utf8)) == nil)
    }

    @Test func claudeIgnoresOtherLines() {
        #expect(ClaudeLimitsReader.parse(claude("{}", id: "init"), now: now) == nil)
        #expect(ClaudeLimitsReader.parse(Data("not json".utf8), now: now) == nil)
    }

    @Test func claudeRequestIsTwoJSONLines() throws {
        let lines = ClaudeLimitsReader.input.split(separator: UInt8(ascii: "\n"))
        #expect(lines.count == 2)
        for line in lines { _ = try JSONSerialization.jsonObject(with: Data(line)) }
    }

    private func codexLine(
        percent: Double, primaryMinutes: Int = 300, day: Int = 18
    ) -> String {
        """
        {"timestamp":"2026-12-\(day)T12:01:23.041Z","type":"event_msg","payload":{"type":\
        "token_count","rate_limits":{"primary":{"used_percent":\(percent),\
        "window_minutes":\(primaryMinutes),"resets_at":1797710000},"secondary":null}}}
        """
    }

    @Test func readsCodexsLastReport() throws {
        let data = Data([codexLine(percent: 20), codexLine(percent: 27), #"{"type":"other"}"#]
            .joined(separator: "\n").utf8)
        let limits = try #require(CodexLimitsReader.latest(in: data))
        #expect(limits.fiveHour?.percent == 27)
        #expect(limits.week == nil)
    }

    @Test func codexWindowsAreToldApartByLength() throws {
        let data = Data(codexLine(percent: 27, primaryMinutes: 10_080).utf8)
        let limits = try #require(CodexLimitsReader.latest(in: data))
        #expect(limits.fiveHour == nil)
        #expect(limits.week?.percent == 27)
    }

    @Test func codexTakesTheNewestReportNotTheNewestFile() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("codex-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let sessions = home.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let fresh = sessions.appendingPathComponent("fresh.jsonl")
        try Data(codexLine(percent: 27).utf8).write(to: fresh)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -60)], ofItemAtPath: fresh.path)
        try Data(codexLine(percent: 99, day: 10).utf8)
            .write(to: sessions.appendingPathComponent("touched.jsonl"))

        #expect(CodexLimitsReader.read(codexHome: home, now: now)?.fiveHour?.percent == 27)
    }

    @Test func codexFallsBackToAnOlderSessionWithAReport() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("codex-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let day = home.appendingPathComponent("sessions/2026/12/18")
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
        let old = day.appendingPathComponent("old.jsonl")
        try Data(codexLine(percent: 27).utf8).write(to: old)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -60)], ofItemAtPath: old.path)
        try Data("{}".utf8).write(to: day.appendingPathComponent("new.jsonl"))

        #expect(CodexLimitsReader.read(codexHome: home, now: now)?.fiveHour?.percent == 27)
        #expect(CodexLimitsReader.read(codexHome: home, now: now + 86400) == nil)
        #expect(CodexLimitsReader.read(codexHome: day, now: now) == nil)
    }
}
