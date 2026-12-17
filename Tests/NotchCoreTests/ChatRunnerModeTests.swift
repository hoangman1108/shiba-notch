import Foundation
import Testing

@testable import NotchCore

@MainActor @Suite(.serialized) struct ChatRunnerModeTests {
    private func canonical(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }

    @Test func askRunsInTheProjectWithItsOwnEnvironment() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let project = fake.folder.appendingPathComponent("project", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let (runner, _) = fake.runner(
            environment: ["CLAUDE_CODE_SESSION_ID": "host", "CLAUDE_CODE_USE_BEDROCK": "1"])
        let id = try #require(
            runner.startChat(agent: .claude, model: nil, mode: .ask, project: project, text: "hi"))
        try await waitUntilIdle(runner, id)

        #expect(fake.directoryLog.map(canonical) == [canonical(project.path)])
        #expect(fake.environmentLog == ["|1|1"])
        #expect(fake.argumentLog.first?.contains("--restricted") == true)
        #expect(runner.chat(id)?.messages.last?.text == "ok")
    }

    @Test func aPlainChatRunsInTheEmptyWorkspace() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "hi"))
        try await waitUntilIdle(runner, id)
        let workspace = fake.folder.appendingPathComponent("workspace").path
        #expect(fake.directoryLog.map(canonical) == [canonical(workspace)])
        #expect(fake.environmentLog == ["||"])
    }

    @Test func aProjectThatIsGoneFailsBeforeLaunch() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let project = fake.folder.appendingPathComponent("moved-away", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let (runner, _) = fake.runner()
        let id = try #require(
            runner.startChat(agent: .claude, model: nil, mode: .ask, project: project, text: "a"))
        try await waitUntilIdle(runner, id)
        try FileManager.default.removeItem(at: project)

        runner.send("again", to: id)
        try await waitUntilIdle(runner, id)
        #expect(fake.argumentLog.count == 1)
        let last = runner.chat(id)?.messages.last
        #expect(last?.status == .failed)
        #expect(last?.errorMessage == ChatFailure.projectMissing(project.path).message)
    }

    @Test func aModeThatNeedsAProjectOrIsntOfferedStartsNothing() {
        let fake = try? ChatFakeCLI()
        defer { fake?.remove() }
        guard let (runner, _) = fake?.runner() else { return }
        let project = URL(fileURLWithPath: "/")
        #expect(runner.startChat(agent: .claude, model: nil, mode: .ask, text: "a") == nil)
        #expect(
            runner.startChat(agent: .codex, model: nil, mode: .code, project: project, text: "a")
                == nil)
        #expect(runner.chats.isEmpty)
    }

    @Test func aWaitingApprovalShowsUntilTheHookAnswers() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let project = fake.folder.appendingPathComponent("project", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let (runner, _) = fake.runner()
        let id = try #require(
            runner.startChat(
                agent: .claude, model: nil, mode: .code, project: project, text: "approve"))

        try await waitFor { runner.activities[id]?.awaitingApproval == "Edit" }
        #expect(runner.activities[id]?.tool == "Edit")
        try await waitFor { runner.activities[id]?.awaitingApproval == nil }
        #expect(runner.isAnswering(id))
        try await waitUntilIdle(runner, id)
        #expect(runner.chat(id)?.messages.last?.text == "done")
    }

    @Test func aCodeChatOwnsItsSessionOnlyWhileItRunsIt() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let project = fake.folder.appendingPathComponent("project", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let (runner, _) = fake.runner()
        let plain = try #require(runner.startChat(agent: .claude, model: nil, text: "slow"))
        let code = try #require(
            runner.startChat(
                agent: .claude, model: nil, mode: .code, project: project, text: "slow"))
        let plainSession = try #require(runner.chat(plain)?.sessionID)
        let codeSession = try #require(runner.chat(code)?.sessionID)
        #expect(runner.codeChat(owning: plainSession) == nil)
        #expect(runner.codeChat(owning: codeSession)?.id == code)

        try await waitUntilIdle(runner, code)
        try await waitUntilIdle(runner, plain)
        // The trailing SessionEnd of the run still belongs to the chat...
        #expect(runner.codeChat(owning: codeSession)?.id == code)
        // ...but later the same id, resumed in Terminal, is the user's own session.
        let later = Date().addingTimeInterval(ChatRunner.codeSessionGrace + 1)
        #expect(runner.codeChat(owning: codeSession, now: later) == nil)
    }

    @Test func codeRefusesAFolderClaudeCodeWasNeverTrustedIn() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent("untrusted-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        let (runner, _) = fake.runner()
        let id = try #require(
            runner.startChat(agent: .claude, model: nil, mode: .code, project: outside, text: "a"))
        try await waitUntilIdle(runner, id)
        #expect(fake.argumentLog.isEmpty)
        let message = ChatFailure.projectUntrusted(outside.path).message
        #expect(runner.chat(id)?.messages.last?.errorMessage == message)

        let ask = try #require(
            runner.startChat(agent: .claude, model: nil, mode: .ask, project: outside, text: "a"))
        try await waitUntilIdle(runner, ask)
        #expect(fake.argumentLog.count == 1)
    }
}
