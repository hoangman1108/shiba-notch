import Foundation
import Testing

@testable import NotchCore

private actor SessionStore {
    private(set) var sessions: [String: AgentSession] = [:]

    func apply(_ event: HookEvent) {
        SessionReducer.apply(event, to: &sessions, now: Date())
    }
}

/// Wired like AppModel: public HookServer init, a real broker, and events folded by SessionReducer.
private struct App {
    let directory: URL
    let broker = ApprovalBroker()
    let store = SessionStore()
    let server: HookServer
    let home: URL

    init() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("e2e-" + UUID().uuidString.prefix(8))
        let socket = directory.appendingPathComponent("n.sock")
        let store = store
        server = HookServer(
            socketURL: socket,
            broker: broker,
            approvalWindow: .seconds(30),
            onEvent: { await store.apply($0) },
            snapshot: { Data("{}".utf8) }
        )
        try server.start()
        home = try HookScript.home(linkingTo: socket.path, in: directory)
    }

    func waitForOnePending() async throws -> PendingApproval {
        try await HookFixtures.waitUntil { await broker.pending().count == 1 }
        return try #require(await broker.pending().first)
    }

    func cleanUp() {
        server.stop()
        try? FileManager.default.removeItem(at: directory)
    }
}

private let permissionRequest = #"""
    {"hook_event_name":"PermissionRequest","session_id":"e2e","cwd":"/tmp/proj",
    "tool_name":"Bash","tool_input":{"command":"rm -rf build\necho done"}}
    """#

@Suite struct EndToEndTests {
    @Test func allowFromTheNotchPrintsTheAllowDecision() async throws {
        let app = try App()
        defer { app.cleanUp() }
        let script = Task {
            try await HookScript.run(["approval"], stdin: permissionRequest, home: app.home)
        }
        let pending = try await app.waitForOnePending()
        #expect(pending.toolName == "Bash")
        #expect(pending.sessionId == "e2e")
        #expect(pending.summary == ApprovalFormatter.summary(
            toolName: "Bash",
            toolInput: .object(["command": .string("rm -rf build\necho done")])
        ))
        #expect(pending.summary.contains("rm -rf build"))

        await app.broker.resolve(id: pending.id, decision: .allow)

        let result = try await script.value
        #expect(result == HookScript.Result(
            status: 0,
            stdout: #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","#
                + #""decision":{"behavior":"allow"}}}"# + "\n"
        ))
        #expect(await app.store.sessions["e2e"]?.cwd == "/tmp/proj")
    }

    @Test func denyFromTheNotchPrintsTheDenyDecisionWithMessage() async throws {
        let app = try App()
        defer { app.cleanUp() }
        let script = Task {
            try await HookScript.run(["approval"], stdin: permissionRequest, home: app.home)
        }
        let pending = try await app.waitForOnePending()

        await app.broker.resolve(id: pending.id, decision: .deny)

        let result = try await script.value
        #expect(result == HookScript.Result(
            status: 0,
            stdout: #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","#
                + #""decision":{"behavior":"deny","message":"Denied from ShibaNotch"}}}"# + "\n"
        ))
    }

    @Test func aDenyNoteReachesClaudeThroughTheHookScriptUnchanged() async throws {
        let app = try App()
        defer { app.cleanUp() }
        let script = Task {
            try await HookScript.run(["approval"], stdin: permissionRequest, home: app.home)
        }
        let pending = try await app.waitForOnePending()
        let note = "use \"git clean -n\" first\nthen ask me"

        await app.broker.resolve(id: pending.id, decision: .denyWithNote(note))

        let result = try await script.value
        let expected = String(decoding: DenyNote.hookResponse(note: note), as: UTF8.self) + "\n"
        #expect(result == HookScript.Result(status: 0, stdout: expected))
    }

    @Test func quittingWithAWaitingHookPrintsEmptyObject() async throws {
        let app = try App()
        defer { app.cleanUp() }
        let script = Task {
            try await HookScript.run(["approval"], stdin: permissionRequest, home: app.home)
        }
        _ = try await app.waitForOnePending()

        await app.broker.cancelAll()
        app.server.stop()

        #expect(try await script.value == HookScript.Result(status: 0, stdout: "{}\n"))
    }

    @Test func eventIsSilentAndUpdatesTheSession() async throws {
        let app = try App()
        defer { app.cleanUp() }
        let prompt = #"""
            {"hook_event_name":"UserPromptSubmit","session_id":"e2e","cwd":"/tmp/proj",
            "prompt":"fix the   flaky\ntest"}
            """#

        let result = try await HookScript.run(["event"], stdin: prompt, home: app.home)

        #expect(result == HookScript.Result(status: 0, stdout: ""))
        let session = try #require(await app.store.sessions["e2e"])
        #expect(session.lastMessage == "fix the flaky test")
        #expect(session.projectName == "proj")
    }

    @Test func serverNotRunningPrintsEmptyObjectForApprovalAndNothingForEvent() async throws {
        let app = try App()
        defer { app.cleanUp() }
        app.server.stop()

        let home = app.home
        let approval = try await HookScript.run(["approval"], stdin: permissionRequest, home: home)
        let event = try await HookScript.run(["event"], stdin: permissionRequest, home: home)

        #expect(approval == HookScript.Result(status: 0, stdout: "{}\n"))
        #expect(event == HookScript.Result(status: 0, stdout: ""))
    }

    @Test func hookScriptAndAppAgreeOnTheSocketPath() throws {
        let script = try String(contentsOf: HookScript.url, encoding: .utf8)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let suffix = String(NotchPaths.socketURL.path.dropFirst(home.count))

        #expect(NotchPaths.socketURL.path.hasPrefix(home + "/"))
        #expect(script.contains(#"socket="$HOME"# + suffix + #"""#))
    }
}
