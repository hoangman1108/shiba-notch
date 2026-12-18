import Darwin
import Foundation
import Synchronization
import Testing

@testable import NotchCore

@MainActor @Suite(.serialized) struct ChatRunnerTests {
    @Test func streamsDeltasThenSavesTheAnswer() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, store) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "slow please"))

        try await waitFor { runner.activities[id]?.text.contains("one") == true }
        #expect(runner.isAnswering(id))
        try await waitUntilIdle(runner, id)

        let chat = try #require(runner.chat(id))
        #expect(chat.messages.map(\.role) == [.user, .assistant])
        #expect(chat.messages.last?.text == "one two three")
        #expect(chat.messages.last?.status == .done)
        #expect(fake.promptLog == ["slow please"])
        #expect(store.loadAll().chats.first?.messages.count == 2)
    }

    @Test func longStreamedAnswerStaysLinear() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "flood"))
        try await waitUntilIdle(runner, id, seconds: 30)
        #expect(runner.chat(id)?.messages.last?.text.count == 50_000)
    }

    @Test func separatesTextBlocksOfOneTurn() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "twoblocks"))
        try await waitUntilIdle(runner, id)
        #expect(runner.chat(id)?.messages.last?.text == "first\n\nsecond")
    }

    @Test func firstMessageSetsTheSessionAndTheNextResumesIt() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: "haiku", text: "hello"))
        try await waitUntilIdle(runner, id)
        runner.send("again", to: id)
        try await waitUntilIdle(runner, id)

        let sessionID = try #require(runner.chat(id)?.sessionID)
        let launches = fake.argumentLog
        #expect(launches.count == 2)
        #expect(launches[0].contains("--session-id \(sessionID)"))
        #expect(launches[1].contains("--resume \(sessionID)"))
        #expect(launches.allSatisfy { $0.contains("--model haiku") && $0.contains("--tools  ") })
        #expect(fake.promptLog == ["hello", "again"])
    }

    @Test func stopKillsTheProcessTreeAndKeepsThePartialAnswer() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "hang"))
        try await waitFor { runner.activities[id]?.text == "partial" }
        let grandchild = try #require(fake.grandchildPID)

        runner.stop(id)
        try await waitUntilIdle(runner, id, seconds: 5)

        #expect(runner.chat(id)?.messages.last?.status == .stopped)
        #expect(runner.chat(id)?.messages.last?.text == "partial")
        try await waitFor(seconds: 5) { kill(grandchild, 0) == -1 && errno == ESRCH }
    }

    @Test func messageTypedWhileAnsweringIsSentWhenTheAnswerFinishes() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "slow"))
        runner.send("next one", to: id)
        runner.send("and this", to: id)
        #expect(runner.activities[id]?.queued?.text == "next one\n\nand this")

        try await waitFor { runner.chat(id)?.messages.count == 4 }
        try await waitUntilIdle(runner, id)

        let messages = try #require(runner.chat(id)?.messages)
        #expect(messages.map(\.role) == [.user, .assistant, .user, .assistant])
        #expect(messages[2].text == "next one\n\nand this")
        #expect(fake.promptLog == ["slow", "next one", "and this"])
        #expect(runner.returnedDrafts[id] == nil)
    }

    @Test func stopHandsTheQueuedMessageBackInsteadOfSendingIt() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "hang"))
        runner.send("follow-up", to: id)
        try await waitFor { runner.activities[id]?.text == "partial" }

        runner.stop(id)
        try await waitUntilIdle(runner, id, seconds: 5)

        #expect(fake.promptLog == ["hang"])
        #expect(runner.takeReturnedDraft(id)?.text == "follow-up")
        #expect(runner.takeReturnedDraft(id) == nil)
    }

    @Test func notLoggedInFailsWithASignInMessageAndReturnsTheQueue() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "auth"))
        runner.send("queued", to: id)
        try await waitUntilIdle(runner, id)

        let answer = try #require(runner.chat(id)?.messages.last)
        #expect(answer.status == .failed)
        #expect(answer.errorMessage == ChatFailure.notLoggedIn(.claude).message)
        #expect(runner.returnedDrafts[id]?.text == "queued")
    }

    @Test func missingBinaryFailsWithoutLaunching() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner(executableFound: false)
        let id = try #require(runner.startChat(agent: .codex, model: nil, text: "hi"))
        try await waitUntilIdle(runner, id)

        #expect(
            runner.chat(id)?.messages.last?.errorMessage
                == ChatFailure.binaryMissing(.codex).message)
        #expect(fake.argumentLog.isEmpty)
    }

    @Test func unexplainedNonZeroExitReportsTheCode() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "crash"))
        try await waitUntilIdle(runner, id)

        let answer = try #require(runner.chat(id)?.messages.last)
        #expect(answer.status == .failed)
        #expect(answer.errorMessage == "Claude stopped with exit code 3.")
    }

    @Test func lostClaudeSessionStartsAgainUnderTheSameID() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "lost"))
        try await waitUntilIdle(runner, id)
        runner.send("lost again", to: id)
        try await waitUntilIdle(runner, id)

        let launches = fake.argumentLog
        #expect(launches.count == 3)
        #expect(launches[1].contains("--resume"))
        #expect(launches[2].contains("--session-id"))
        #expect(runner.chat(id)?.messages.last?.status == .done)
        #expect(runner.chat(id)?.messages.last?.text == "fresh")
    }

    @Test func codexSavesTheThreadAndResumesIt() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, store) = fake.runner(codexDefault: "gpt-test")
        let id = try #require(runner.startChat(agent: .codex, model: nil, text: "codex"))
        try await waitUntilIdle(runner, id)
        runner.send("codex more", to: id)
        try await waitUntilIdle(runner, id)

        #expect(runner.chat(id)?.sessionID == "thread-1")
        #expect(runner.chat(id)?.messages.last?.text == "hi\n\nagain")
        let launches = fake.argumentLog
        #expect(!launches[0].contains("resume"))
        #expect(launches[1].contains("-m gpt-test resume thread-1 -"))
        #expect(store.loadAll().chats.first?.sessionID == "thread-1")
    }

    @Test func codexErrorLineThenFinishedTurnIsAnAnswer() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .codex, model: nil, text: "codexwarn"))
        runner.send("queued", to: id)
        try await waitUntilIdle(runner, id)
        try await waitUntilIdle(runner, id)
        let messages = try #require(runner.chat(id)?.messages)
        #expect(messages[1].status == .done)
        #expect(messages[1].text == "done")
        #expect(messages.count == 4)
    }

    @Test func stopAllKillsACLIThatIgnoresSIGTERM() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "stubborn"))
        try await waitFor { runner.activities[id]?.text == "partial" }
        let pid = try #require(fake.stubbornPID)

        await runner.stopAll()

        #expect(kill(pid, 0) == -1 && errno == ESRCH)
        #expect(runner.chat(id)?.messages.last?.status == .stopped)
        #expect(runner.chat(id)?.messages.last?.text == "partial")
    }

    @Test func executableIsLookedUpOncePerAgent() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let lookups = Mutex(0)
        let path = fake.executable.path
        var environment = ProcessInfo.processInfo.environment
        environment["FAKE_DIR"] = fake.folder.path
        let runner = ChatRunner(configuration: ChatRunner.Configuration(
            store: ChatStore(directory: fake.folder.appendingPathComponent("chats")),
            workspace: fake.folder.appendingPathComponent("workspace"),
            environment: environment,
            resolveExecutable: { _ in
                lookups.withLock { $0 += 1 }
                return path
            }))
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "one"))
        try await waitUntilIdle(runner, id)
        runner.send("two", to: id)
        try await waitUntilIdle(runner, id)
        #expect(lookups.withLock { $0 } == 1)
    }

    @Test func codexSignedOutMapsToSignIn() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .codex, model: nil, text: "codexfail"))
        try await waitUntilIdle(runner, id)
        #expect(
            runner.chat(id)?.messages.last?.errorMessage
                == ChatFailure.notLoggedIn(.codex).message)
    }

    @Test func deleteStopsTheRunAndRemovesTheFile() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, store) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "hang"))
        try await waitFor { runner.activities[id]?.text == "partial" }
        let grandchild = try #require(fake.grandchildPID)

        runner.delete(id)

        #expect(runner.chat(id) == nil)
        #expect(!runner.isAnswering(id))
        try await waitFor(seconds: 5) { kill(grandchild, 0) == -1 && errno == ESRCH }
        try await Task.sleep(for: .milliseconds(200))
        #expect(store.loadAll().chats.isEmpty)
    }

    @Test func blankTextStartsNothing() throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        #expect(runner.startChat(agent: .claude, model: nil, text: " \n ") == nil)
        #expect(runner.chats.isEmpty)
    }

    @Test func reloadedRunnerSeesSavedChatsNewestFirst() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let first = try #require(runner.startChat(agent: .claude, model: nil, text: "a"))
        try await waitUntilIdle(runner, first)
        let second = try #require(runner.startChat(agent: .claude, model: nil, text: "b"))
        try await waitUntilIdle(runner, second)

        let (reloaded, _) = fake.runner()
        #expect(reloaded.chats.map(\.id) == [second, first])
        #expect(reloaded.chats.first?.sessionStarted == true)
    }

    @Test func chatMovedToDesktopSendsNothingAndStaysMovedAfterReload() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "a"))
        try await waitUntilIdle(runner, id)
        let movedAt = Date(timeIntervalSince1970: 1_800_000_000)

        runner.setMovedToDesktop(id, at: movedAt)
        runner.send("b", to: id)

        #expect(!runner.isAnswering(id))
        #expect(runner.chat(id)?.messages.count == 2)
        #expect(fake.promptLog == ["a"])
        let (reloaded, _) = fake.runner()
        #expect(reloaded.chat(id)?.movedToDesktopAt == movedAt)
    }

    @Test func chatSavedBeforeTheDesktopMoveExistedIsNotInDesktop() throws {
        let json = """
            {"agent":"claude","createdAt":"2026-01-01T00:00:00.000Z",
             "id":"7C9E6679-7425-40DE-944B-E07FC1F90AE7","messages":[],
             "sessionStarted":true,"updatedAt":"2026-01-01T00:00:00.000Z"}
            """
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data(json.utf8).write(
            to: directory.appendingPathComponent("7C9E6679-7425-40DE-944B-E07FC1F90AE7.json"))

        let loaded = ChatStore(directory: directory).loadAll()

        #expect(loaded.unreadable.isEmpty)
        #expect(loaded.chats.first?.isInDesktop == false)
    }

    @Test func messageQueuedBeforeTheMoveToDesktopComesBackToTheField() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "slow please"))
        try await waitFor { runner.activities[id]?.text.contains("one") == true }
        runner.send("queued", to: id)

        runner.setMovedToDesktop(id, at: .now)
        try await waitUntilIdle(runner, id)

        #expect(runner.takeReturnedDraft(id)?.text == "queued")
        #expect(fake.promptLog == ["slow please"])
    }
}
