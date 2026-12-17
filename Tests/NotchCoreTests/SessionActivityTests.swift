import Foundation
import Testing

@testable import NotchCore

@Suite struct SessionActivityTests {
    let start = Date(timeIntervalSince1970: 1_000_000)

    func toolUse(_ tool: String?, _ fields: [String: JSONValue] = [:]) -> HookEvent {
        HookEvent(
            hookEventName: "PreToolUse",
            sessionId: "s1",
            cwd: "/tmp/app",
            toolName: tool,
            toolInput: .object(fields)
        )
    }

    func plain(_ name: String) -> HookEvent {
        HookEvent(hookEventName: name, sessionId: "s1", cwd: "/tmp/app")
    }

    @Test func preToolUseStoresLabelAndTime() throws {
        var sessions: [String: AgentSession] = [:]
        let edit = toolUse("Edit", ["file_path": .string("/a/Navigation.swift")])
        SessionReducer.apply(edit, to: &sessions, now: start)
        let session = try #require(sessions["s1"])
        #expect(session.activity == "Editing Navigation.swift")
        #expect(session.activityAt == start)
    }

    @Test func laterToolUseReplacesActivity() throws {
        var sessions: [String: AgentSession] = [:]
        let read = toolUse("Read", ["file_path": .string("/a.txt")])
        SessionReducer.apply(read, to: &sessions, now: start)
        let later = start.addingTimeInterval(5)
        SessionReducer.apply(toolUse("Bash", ["command": .string("ls")]), to: &sessions, now: later)
        let session = try #require(sessions["s1"])
        #expect(session.activity == "Running ls")
        #expect(session.activityAt == later)
    }

    func notification(_ type: String) -> HookEvent {
        HookEvent(
            hookEventName: "Notification",
            sessionId: "s1",
            cwd: "/tmp/app",
            notificationType: type,
            message: "Claude needs you"
        )
    }

    @Test func approvalWaitKeepsActivity() throws {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(toolUse("Bash", ["command": .string("ls")]), to: &sessions, now: start)
        let later = start.addingTimeInterval(1)
        SessionReducer.apply(plain("PermissionRequest"), to: &sessions, now: later)
        SessionReducer.apply(notification("permission_prompt"), to: &sessions, now: later)
        #expect(sessions["s1"]?.activity == "Running ls")
        #expect(sessions["s1"]?.activityAt == start)
    }

    @Test(arguments: ["agent_needs_input", "elicitation_dialog", "idle_prompt"])
    func waitingForUserClearsActivity(type: String) {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(toolUse("Bash", ["command": .string("ls")]), to: &sessions, now: start)
        SessionReducer.apply(notification(type), to: &sessions, now: start.addingTimeInterval(1))
        #expect(sessions["s1"]?.activity == nil)
        #expect(sessions["s1"]?.lastMessage == "Claude needs you")
    }

    @Test func newPromptClearsActivityLeftByInterruptedTurn() {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(toolUse("Bash", ["command": .string("ls")]), to: &sessions, now: start)
        let prompt = HookEvent(
            hookEventName: "UserPromptSubmit", sessionId: "s1", cwd: "/tmp/app", prompt: "next"
        )
        SessionReducer.apply(prompt, to: &sessions, now: start.addingTimeInterval(1))
        #expect(sessions["s1"]?.activity == nil)
        #expect(sessions["s1"]?.activityAt == nil)
    }

    @Test func stopClearsActivity() throws {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(toolUse("Bash", ["command": .string("ls")]), to: &sessions, now: start)
        SessionReducer.apply(plain("Stop"), to: &sessions, now: start.addingTimeInterval(1))
        let session = try #require(sessions["s1"])
        #expect(session.activity == nil)
        #expect(session.activityAt == nil)
    }

    @Test(arguments: [nil, ""])
    func preToolUseWithoutToolNameKeepsActivity(tool: String?) {
        var sessions: [String: AgentSession] = [:]
        SessionReducer.apply(toolUse("Bash", ["command": .string("ls")]), to: &sessions, now: start)
        SessionReducer.apply(toolUse(tool), to: &sessions, now: start.addingTimeInterval(1))
        #expect(sessions["s1"]?.activity == "Running ls")
    }

    @Test func activityNeverHoldsMessageText() throws {
        var sessions: [String: AgentSession] = [:]
        let write = toolUse("Write", [
            "file_path": .string("/a/notes.md"),
            "content": .string("private body text"),
        ])
        SessionReducer.apply(write, to: &sessions, now: start)
        let activity = try #require(sessions["s1"]?.activity)
        #expect(!activity.contains("private"))
    }
}
