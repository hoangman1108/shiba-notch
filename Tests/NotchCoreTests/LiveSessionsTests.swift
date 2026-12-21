import Foundation
import Testing

@testable import NotchCore

private let start = Date(timeIntervalSince1970: 1_797_700_000)
private let maxIdle: TimeInterval = 1800

private func live(
    _ id: String = "s1", status: String = "idle", since: Date = start, waitingFor: String? = nil,
    entrypoint: String = "cli"
) -> LiveSessionScan.Entry {
    LiveSessionScan.Entry(
        session: LiveSession(
            pid: 1, sessionId: id, cwd: "/tmp/app", kind: "interactive", name: "Fix login",
            status: status, waitingFor: waitingFor, startedAt: start.timeIntervalSince1970 * 1000,
            statusUpdatedAt: since.timeIntervalSince1970 * 1000, entrypoint: entrypoint),
        focus: FocusTarget(entrypoint: "cli", termProgram: "ghostty"))
}

private func row(_ id: String = "s1", phase: AgentPhase = .idle, at: Date = start) -> AgentSession {
    AgentSession(
        id: id, cwd: "/tmp/app", phase: phase, lastEventAt: at, activity: "Running tests",
        activityAt: at, turnStartedAt: at)
}

private func reconciled(
    _ rows: [AgentSession], running: [LiveSessionScan.Entry] = [], crashed: Set<String> = [],
    ended: [String: Date] = [:], after seconds: TimeInterval
) -> [String: AgentSession] {
    var sessions = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
    let scan = LiveSessionScan(
        running: Dictionary(uniqueKeysWithValues: running.map { ($0.session.sessionId, $0) }),
        crashed: crashed)
    SessionReducer.reconcile(
        &sessions, with: scan, ended: ended, now: start.addingTimeInterval(seconds),
        maxIdle: maxIdle)
    return sessions
}

@Suite struct SessionReconcileTests {
    @Test func withoutAFileARowGoesAfterMaxIdle() {
        #expect(reconciled([row()], after: maxIdle).keys.contains("s1"))
        #expect(reconciled([row()], after: maxIdle + 1).isEmpty)
    }

    @Test func aRunningSessionStaysHoweverLongItIsSilent() {
        let kept = reconciled([row()], running: [live()], after: 86_400)
        #expect(kept["s1"]?.phase == .idle)
        #expect(kept["s1"]?.isQuiet == true)
    }

    @Test func aLongCommandKeepsItsRowWorking() {
        let kept = reconciled(
            [row(phase: .working)], running: [live(status: "busy")], after: 7200)["s1"]
        #expect(kept?.phase == .working)
        #expect(kept?.activity == "Running tests")
        #expect(kept?.isQuiet == false)
    }

    @Test func aCrashedSessionGoesAtOnce() {
        #expect(reconciled([row(phase: .working)], crashed: ["s1"], after: 5).isEmpty)
    }

    @Test func aRunningSessionWithoutARowIsAdded() throws {
        let added = try #require(reconciled([], running: [live(status: "busy")], after: 60)["s1"])
        #expect(added.displayName == "Fix login")
        #expect(added.phase == .working)
        #expect(added.startedAt == start)
        #expect(added.focus.termProgram == "ghostty")
        #expect(!added.hasSentHook)
    }

    @Test func aSessionThatJustEndedIsNotAddedBack() {
        #expect(reconciled([], running: [live()], ended: ["s1": start + 5], after: 5).isEmpty)
    }

    @Test func aSessionResumedAfterItEndedIsAdded() {
        #expect(reconciled([], running: [live()], ended: ["s1": start - 5], after: 5).count == 1)
    }

    @Test func aRowKnownOnlyFromItsFileLeavesWithIt() {
        let known = reconciled([], running: [live()], after: 0)
        #expect(reconciled(Array(known.values), after: 5).isEmpty)
    }

    @Test func printModeRunsAreNotAdded() {
        #expect(reconciled([], running: [live(entrypoint: "sdk-cli")], after: 5).isEmpty)
    }

    @Test(arguments: [
        ("permission prompt", AgentPhase.waitingForApproval), ("input needed", .needsInput),
        ("dialog open", .idle),
    ])
    func aWaitingFileSetsANewRowsPhase(waitingFor: String, expected: AgentPhase) {
        let entry = live(status: "waiting", waitingFor: waitingFor)
        #expect(reconciled([], running: [entry], after: 5)["s1"]?.phase == expected)
    }

    @Test(arguments: ["dialog open", "permission prompt"])
    func aWaitDoesNotEndATurn(waitingFor: String) {
        let entry = live(status: "waiting", since: start + 20, waitingFor: waitingFor)
        let session = reconciled([row(phase: .working)], running: [entry], after: 60)["s1"]
        #expect(session?.phase == .working)
        #expect(session?.turnStartedAt == start)
    }

    @Test func untilAHookArrivesTheFileSetsThePhase() {
        var sessions = reconciled([], running: [live(status: "busy")], after: 0)
        let idle = live(since: start.addingTimeInterval(30))
        SessionReducer.reconcile(
            &sessions, with: LiveSessionScan(running: ["s1": idle]),
            now: start.addingTimeInterval(60), maxIdle: maxIdle)
        #expect(sessions["s1"]?.phase == .idle)
        #expect(sessions["s1"]?.lastEventAt == start.addingTimeInterval(30))
    }

    @Test func anInterruptedTurnEnds() {
        let idle = live(since: start.addingTimeInterval(20))
        let session = reconciled([row(phase: .working)], running: [idle], after: 60)["s1"]
        #expect(session?.phase == .idle)
        #expect(session?.activity == nil)
        #expect(session?.turnStartedAt == nil)
    }

    @Test func anIdleStatusOlderThanTheLastHookIsIgnored() {
        let idle = live(since: start.addingTimeInterval(-20))
        let session = reconciled([row(phase: .working)], running: [idle], after: 60)["s1"]
        #expect(session?.phase == .working)
    }

    @Test(arguments: [AgentPhase.waitingForApproval, .needsInput])
    func escAtAPromptEndsTheWait(phase: AgentPhase) {
        let idle = live(since: start.addingTimeInterval(20))
        #expect(reconciled([row(phase: phase)], running: [idle], after: 30)["s1"]?.phase == .idle)
    }

    @Test func aHookWakesAQuietRow() throws {
        var sessions = reconciled([row()], running: [live()], after: 86_400)
        let json = #"{"hook_event_name":"UserPromptSubmit","session_id":"s1","cwd":"/tmp/app"}"#
        let event = try HookEvent.decode(Data(json.utf8))
        SessionReducer.apply(event, to: &sessions, now: start.addingTimeInterval(86_410))
        #expect(sessions["s1"]?.isQuiet == false)
    }

    @Test func quietRowsSortLast() {
        var old = row("old")
        old.isQuiet = true
        let new = row("new", at: start.addingTimeInterval(60))
        #expect([old, new].sorted(by: AgentSession.displayOrder).map(\.id) == ["new", "old"])
    }
}

@Suite struct LiveSessionReaderTests {
    private func scan(
        _ files: [String: String], presence: ProcessInspector.Presence
    ) throws -> LiveSessionScan {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("sessions-" + UUID().uuidString.prefix(8))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (name, text) in files {
            try Data(text.utf8).write(to: folder.appendingPathComponent(name))
        }
        return LiveSessionReader(
            folder: folder, presence: { $0 == 99 ? .gone : presence },
            environment: { _ in ["TERM_PROGRAM": "ghostty", "TMUX_PANE": "%2"] }
        ).scan()
    }

    private func json(pid: Int = 7, entrypoint: String = "cli") -> String {
        #"""
        {"pid":\#(pid),"sessionId":"s1","cwd":"/p","kind":"interactive","status":"idle",
        "procStart":"Sun Dec  6 15:18:37 2026","entrypoint":"\#(entrypoint)",
        "hostSessionId":"local_a","messagingSocketPath":"/tmp/cc-socks/7.sock"}
        """#
    }

    private let recorded = Date(timeIntervalSince1970: 1_796_570_317)

    @Test func theRecordedStartIsReadAsUTC() {
        #expect(LiveSessionReader.parseStart("Sun Dec  6 15:18:37 2026") == recorded)
        #expect(LiveSessionReader.parseStart("yesterday") == nil)
    }

    @Test func aProcessWithTheRecordedStartIsRunning() throws {
        let found = try scan(["7.json": json()], presence: .running(startedAt: recorded))
        #expect(found.running["s1"]?.focus == FocusTarget(
            hostSessionId: "local_a", entrypoint: "cli", termProgram: "ghostty", tmuxPane: "%2",
            messagingSocket: "/tmp/cc-socks/7.sock"))
    }

    @Test func aReusedPidMeansTheSessionCrashed() throws {
        let later = recorded.addingTimeInterval(3600)
        let found = try scan(["7.json": json()], presence: .running(startedAt: later))
        #expect(found == LiveSessionScan(crashed: ["s1"]))
    }

    @Test func anUnknownStartCountsAsRunning() throws {
        let found = try scan(["7.json": json()], presence: .running(startedAt: nil))
        #expect(found.running["s1"] != nil)
    }

    @Test func aResumedSessionOutranksItsCrashedFile() throws {
        let found = try scan(
            ["99.json": json(pid: 99), "7.json": json()], presence: .running(startedAt: recorded))
        #expect(found.running["s1"] != nil)
        #expect(found.crashed.isEmpty)
    }

    @Test func aDesktopSessionTakesNoTerminalFromItsEnvironment() throws {
        let found = try scan(
            ["7.json": json(entrypoint: "claude-desktop")],
            presence: .running(startedAt: recorded))
        #expect(found.running["s1"]?.focus.termProgram == nil)
    }

    @Test func unreadableAndOtherFilesAreSkipped() throws {
        let found = try scan(
            ["1.json": "{", "2.json": #"{"pid":2}"#, "7.key": json()],
            presence: .running(startedAt: recorded))
        #expect(found == LiveSessionScan())
    }

    @Test func aMissingFolderFindsNothing() {
        let folder = URL(fileURLWithPath: "/nonexistent/sessions")
        #expect(LiveSessionReader(folder: folder).scan() == LiveSessionScan())
    }
}

@Suite struct ProcessInspectorTests {
    private func arguments(_ strings: [String], count: Int32) -> ArraySlice<UInt8> {
        var bytes = withUnsafeBytes(of: count) { Array($0) }
        bytes += Array("/bin/claude".utf8) + [0, 0, 0]
        for string in strings { bytes += Array(string.utf8) + [0] }
        return (bytes + [0, 0])[...]
    }

    @Test func onlyWantedVariablesAreRead() {
        let bytes = arguments(
            ["claude", "TERM_PROGRAM=argument", "SECRET=x", "TERM_PROGRAM=ghostty", "TERM=a"],
            count: 2)
        let found = ProcessInspector.environment(inArguments: bytes, names: ["TERM_PROGRAM"])
        #expect(found == ["TERM_PROGRAM": "ghostty"])
    }

    @Test func truncatedArgumentsFindNothing() {
        for length in 0..<16 {
            let bytes = arguments(["claude"], count: 9).prefix(length)
            #expect(ProcessInspector.environment(inArguments: bytes, names: ["A"]).isEmpty)
        }
    }

    @Test func aChildProcessIsSeenThenGone() throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        let pid = child.processIdentifier
        guard case .running(let started?) = ProcessInspector.presence(of: pid) else {
            Issue.record("expected a running child with a start time")
            return
        }
        #expect(abs(started.timeIntervalSinceNow) < 5)
        child.terminate()
        child.waitUntilExit()
        #expect(ProcessInspector.presence(of: pid) == .gone)
    }
}
