import Foundation
import Testing

@testable import NotchCore

@Suite struct SessionReducerTests {
    let start = Date(timeIntervalSince1970: 1_000_000)

    func event(
        _ name: String,
        session: String = "s1",
        cwd: String = "/tmp/project",
        message: String? = nil,
        prompt: String? = nil,
        lastAssistantMessage: String? = nil
    ) -> HookEvent {
        HookEvent(
            hookEventName: name,
            sessionId: session,
            cwd: cwd,
            message: message,
            prompt: prompt,
            lastAssistantMessage: lastAssistantMessage
        )
    }

    @Test func firstEventCreatesSession() throws {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(event("UserPromptSubmit", cwd: "/a/b/app"), to: &sessions, now: start)
        let session = try #require(sessions["s1"])
        #expect(session.id == "s1")
        #expect(session.cwd == "/a/b/app")
        #expect(session.projectName == "app")
        #expect(session.lastEventAt == start)
        #expect(sessions.count == 1)
    }

    @Test func laterEventUpdatesCwdAndTimestamp() throws {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(event("UserPromptSubmit", cwd: "/old"), to: &sessions, now: start)
        let later = start.addingTimeInterval(42)
        SessionReducer.apply(event("PreToolUse", cwd: "/new"), to: &sessions, now: later)
        let session = try #require(sessions["s1"])
        #expect(session.cwd == "/new")
        #expect(session.lastEventAt == later)
        #expect(sessions.count == 1)
    }

    @Test func sessionsAreKeyedIndependently() {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(event("Stop", session: "a"), to: &sessions, now: start)
        SessionReducer.apply(event("Stop", session: "b"), to: &sessions, now: start)
        #expect(Set(sessions.keys) == ["a", "b"])
    }

    @Test func sessionEndRemovesOnlyThatSession() {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(event("UserPromptSubmit", session: "a"), to: &sessions, now: start)
        SessionReducer.apply(event("UserPromptSubmit", session: "b"), to: &sessions, now: start)
        SessionReducer.apply(event("SessionEnd", session: "a"), to: &sessions, now: start)
        #expect(sessions["a"] == nil)
        #expect(sessions["b"] != nil)
    }

    @Test func sessionEndForUnknownSessionCreatesNothing() {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(event("SessionEnd", session: "ghost"), to: &sessions, now: start)
        #expect(sessions.isEmpty)
    }

    @Test func notificationMessageIsStored() {
        var sessions: [String: AgentSession] = [:]
        let note = event("Notification", message: "Claude needs your permission to use Bash")
        SessionReducer.apply(note, to: &sessions, now: start)
        #expect(sessions["s1"]?.lastMessage == "Claude needs your permission to use Bash")
    }

    @Test func stopAndPromptMessagesAreStored() {
        var sessions: [String: AgentSession] = [:]
        let prompt = event("UserPromptSubmit", prompt: "fix the build")
        SessionReducer.apply(prompt, to: &sessions, now: start)
        #expect(sessions["s1"]?.lastMessage == "fix the build")
        let stop = event("Stop", lastAssistantMessage: "Done.")
        SessionReducer.apply(stop, to: &sessions, now: start)
        #expect(sessions["s1"]?.lastMessage == "Done.")
    }

    @Test func onlyPromptMessagesAreMarkedAsPrompt() {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(event("UserPromptSubmit", prompt: "hello"), to: &sessions, now: start)
        #expect(sessions["s1"]?.lastMessageIsPrompt == true)
        SessionReducer.apply(event("PreToolUse"), to: &sessions, now: start)
        #expect(sessions["s1"]?.lastMessageIsPrompt == true)
        let stop = event("Stop", lastAssistantMessage: "Done.")
        SessionReducer.apply(stop, to: &sessions, now: start)
        #expect(sessions["s1"]?.lastMessageIsPrompt == false)
        SessionReducer.apply(event("UserPromptSubmit", prompt: "again"), to: &sessions, now: start)
        let note = event("Notification", message: "Claude needs you")
        SessionReducer.apply(note, to: &sessions, now: start)
        #expect(sessions["s1"]?.lastMessageIsPrompt == false)
    }

    @Test func eventsWithoutMessageKeepPreviousMessage() {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(event("UserPromptSubmit", prompt: "hello"), to: &sessions, now: start)
        SessionReducer.apply(event("PreToolUse"), to: &sessions, now: start)
        let blank = event("Stop", lastAssistantMessage: "  \n ")
        SessionReducer.apply(blank, to: &sessions, now: start)
        SessionReducer.apply(event("Stop"), to: &sessions, now: start)
        #expect(sessions["s1"]?.lastMessage == "hello")
    }

    @Test(arguments: ["", "   ", " \n\t "])
    func blankNotificationKeepsPreviousMessage(blank: String) {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(event("UserPromptSubmit", prompt: "hello"), to: &sessions, now: start)
        SessionReducer.apply(event("Notification", message: blank), to: &sessions, now: start)
        #expect(sessions["s1"]?.lastMessage == "hello")
    }

    @Test func multiLineNotificationIsCollapsedToOneLine() {
        var sessions: [String: AgentSession] = [:]
        let note = event("Notification", message: "Waiting\n\n  for\tinput")
        SessionReducer.apply(note, to: &sessions, now: start)
        #expect(sessions["s1"]?.lastMessage == "Waiting for input")
    }

    @Test func longNotificationIsCappedOnWordBoundary() throws {
        var sessions: [String: AgentSession] = [:]
        let words = String(repeating: "word ", count: 2000)
        SessionReducer.apply(event("Notification", message: words), to: &sessions, now: start)
        let message = try #require(sessions["s1"]?.lastMessage)
        #expect(message.count <= 140)
        #expect(message.hasSuffix("word…"))
    }

    @Test func multiLineMessageIsCollapsedToOneLine() {
        var sessions: [String: AgentSession] = [:]
        let stop = event("Stop", lastAssistantMessage: "Line one.\n\n  Line\ttwo.")
        SessionReducer.apply(stop, to: &sessions, now: start)
        #expect(sessions["s1"]?.lastMessage == "Line one. Line two.")
    }

    @Test func messageAtLimitIsNotTruncated() {
        var sessions: [String: AgentSession] = [:]
        let exact = String(repeating: "a", count: 140)
        SessionReducer.apply(event("Stop", lastAssistantMessage: exact), to: &sessions, now: start)
        #expect(sessions["s1"]?.lastMessage == exact)
    }

    @Test func longMessageIsCutOnWordBoundary() throws {
        var sessions: [String: AgentSession] = [:]
        let words = Array(repeating: "word", count: 40).joined(separator: " ")
        SessionReducer.apply(event("Stop", lastAssistantMessage: words), to: &sessions, now: start)
        let message = try #require(sessions["s1"]?.lastMessage)
        #expect(message.count <= 140)
        #expect(message.hasSuffix("word…"))
        #expect(words.hasPrefix(String(message.dropLast())))
    }

    @Test func cutLandingOnSpaceKeepsTheLastWholeWord() throws {
        var sessions: [String: AgentSession] = [:]
        let text = String(repeating: "a", count: 139) + " tail"
        SessionReducer.apply(event("UserPromptSubmit", prompt: text), to: &sessions, now: start)
        let message = try #require(sessions["s1"]?.lastMessage)
        #expect(message == String(repeating: "a", count: 139) + "…")
    }

    @Test func singleLongWordIsHardCut() throws {
        var sessions: [String: AgentSession] = [:]
        let text = String(repeating: "x", count: 500)
        SessionReducer.apply(event("UserPromptSubmit", prompt: text), to: &sessions, now: start)
        let message = try #require(sessions["s1"]?.lastMessage)
        #expect(message == String(repeating: "x", count: 139) + "…")
    }

    @Test func truncationCountsGraphemesNotScalars() throws {
        var sessions: [String: AgentSession] = [:]
        let text = String(repeating: "👩‍👩‍👧 ", count: 100)
        SessionReducer.apply(event("Stop", lastAssistantMessage: text), to: &sessions, now: start)
        let message = try #require(sessions["s1"]?.lastMessage)
        #expect(message.count <= 140)
        #expect(message.hasSuffix("👩‍👩‍👧…"))
    }

    @Test func pruneDropsOnlySessionsIdleLongerThanMaxIdle() {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(event("Stop", session: "stale"), to: &sessions, now: start)
        let edgeTime = start.addingTimeInterval(40)
        SessionReducer.apply(event("Stop", session: "edge"), to: &sessions, now: edgeTime)
        let freshTime = start.addingTimeInterval(90)
        SessionReducer.apply(event("Stop", session: "fresh"), to: &sessions, now: freshTime)
        SessionReducer.prune(&sessions, now: start.addingTimeInterval(100), maxIdle: 60)
        #expect(Set(sessions.keys) == ["edge", "fresh"])
    }

    @Test func pruneOnEmptyMapIsNoOp() {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.prune(&sessions, now: start, maxIdle: 0)
        #expect(sessions.isEmpty)
    }
}

@Suite struct SessionReducerFocusTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func event(_ name: String, focus: FocusTarget?) -> HookEvent {
        HookEvent(hookEventName: name, sessionId: "s1", cwd: "/tmp/p", focus: focus)
    }

    @Test func focusPersistsAcrossEventsWithoutIt() throws {
        var sessions: [String: AgentSession] = [:]
        let first = FocusTarget(hostSessionId: "local_a", entrypoint: "claude-desktop")
        SessionReducer.apply(event("UserPromptSubmit", focus: first), to: &sessions, now: now)
        SessionReducer.apply(event("PreToolUse", focus: nil), to: &sessions, now: now)
        SessionReducer.apply(event("Stop", focus: FocusTarget()), to: &sessions, now: now)
        #expect(try #require(sessions["s1"]).focus == first)
    }

    @Test func emptyFieldsKeepOldValuesAndNewValuesReplaceThem() throws {
        var sessions: [String: AgentSession] = [:]
        let first = FocusTarget(hostSessionId: "local_a", termProgram: "ghostty", tmuxPane: "%1")
        let second = FocusTarget(hostSessionId: "", entrypoint: "cli", tmuxPane: "%2")
        SessionReducer.apply(event("UserPromptSubmit", focus: first), to: &sessions, now: now)
        SessionReducer.apply(event("PreToolUse", focus: second), to: &sessions, now: now)
        #expect(try #require(sessions["s1"]).focus == FocusTarget(
            hostSessionId: "local_a",
            entrypoint: "cli",
            termProgram: "ghostty",
            tmuxPane: "%2"
        ))
    }

    @Test func sessionWithoutFocusEventsHasEmptyTarget() throws {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(event("UserPromptSubmit", focus: nil), to: &sessions, now: now)
        #expect(try #require(sessions["s1"]).focus == FocusTarget())
    }
}

@Suite struct SessionDisplayOrderTests {
    let start = Date(timeIntervalSince1970: 1_000_000)

    func event(_ name: String, session: String) -> HookEvent {
        HookEvent(hookEventName: name, sessionId: session, cwd: "/tmp/\(session)")
    }

    func ordered(_ sessions: [String: AgentSession]) -> [String] {
        sessions.values.sorted(by: AgentSession.displayOrder).map(\.id)
    }

    @Test func phaseChangesNeverMoveARow() {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(event("UserPromptSubmit", session: "b"), to: &sessions, now: start)
        SessionReducer.apply(
            event("UserPromptSubmit", session: "a"), to: &sessions, now: start + 5)
        #expect(ordered(sessions) == ["b", "a"])
        SessionReducer.apply(
            event("PermissionRequest", session: "a"), to: &sessions, now: start + 10)
        SessionReducer.apply(event("Stop", session: "b"), to: &sessions, now: start + 11)
        #expect(ordered(sessions) == ["b", "a"])
        #expect(sessions["a"]?.startedAt == start + 5)
    }

    @Test func sessionsStartedTogetherSortById() {
        var sessions: [String: AgentSession] = [:]
        for id in ["c", "a", "b"] {
            SessionReducer.apply(event("UserPromptSubmit", session: id), to: &sessions, now: start)
        }
        #expect(ordered(sessions) == ["a", "b", "c"])
    }
}
