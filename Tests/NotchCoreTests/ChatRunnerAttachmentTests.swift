import Foundation
import Testing

@testable import NotchCore

@MainActor @Suite(.serialized) struct ChatRunnerAttachmentTests {
    private func blocks(_ line: String) throws -> [[String: Any]] {
        let object = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
        let message = object?["message"] as? [String: Any]
        return try #require(message?["content"] as? [[String: Any]])
    }

    @Test func claudeGetsTheFilesOnStdinAndTheMessageKeepsThem() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let (runner, store) = fake.runner()
        let image = try runner.attachmentStore.importFile(try files.image(.png, named: "a.png"))

        let id = try #require(
            runner.startChat(agent: .claude, model: nil, text: "what is it", attachments: [image]))
        try await waitUntilIdle(runner, id)

        #expect(fake.promptLog == ["what is it"])
        #expect(try blocks(fake.stdinLog[0]).map { $0["type"] as? String } == ["image", "text"])
        let saved = try #require(store.loadAll().chats.first?.messages.first)
        #expect(saved.attachments == [image])
        #expect(runner.chat(id)?.messages.last?.text == "ok")
    }

    @Test func codexGetsImagesAsArgumentsOnTheFollowUpToo() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let (runner, _) = fake.runner()
        let first = try runner.attachmentStore.importFile(try files.image(.png, named: "1.png"))
        let second = try runner.attachmentStore.importFile(try files.image(.png, named: "2.png"))

        let id = try #require(
            runner.startChat(agent: .codex, model: nil, text: "codex one", attachments: [first]))
        try await waitUntilIdle(runner, id)
        runner.send("codex two", attachments: [second], to: id)
        try await waitUntilIdle(runner, id)

        let firstPath = runner.attachmentStore.url(for: first).path
        let secondPath = runner.attachmentStore.url(for: second).path
        #expect(fake.argumentLog[0].hasSuffix("--image=\(firstPath) -"))
        #expect(fake.argumentLog[1].hasSuffix("--image=\(secondPath) resume thread-1 -"))
    }

    @Test func queuedFilesTravelWithTheQueuedText() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let (runner, _) = fake.runner()
        let note = try runner.attachmentStore.importFile(
            try files.write(Data("TURQUOISE".utf8), named: "note.txt"))
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "slow"))
        try await waitFor { runner.activities[id]?.text.isEmpty == false }

        runner.send("", attachments: [note], to: id)
        runner.send("read this", to: id)
        #expect(runner.activities[id]?.queued == ChatDraft(text: "read this", attachments: [note]))
        try await waitFor { runner.chat(id)?.messages.count == 4 }

        let sent = try #require(runner.chat(id)?.messages[2])
        #expect(sent.text == "read this")
        #expect(sent.attachments == [note])
        #expect(try blocks(fake.stdinLog[1]).first?["title"] as? String == "note.txt")
    }

    @Test func stopHandsQueuedFilesBack() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let (runner, _) = fake.runner()
        let note = try runner.attachmentStore.importFile(
            try files.write(Data("x".utf8), named: "note.txt"))
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "hang"))
        try await waitFor { runner.activities[id]?.text == "partial" }

        runner.send("", attachments: [note], to: id)
        runner.stop(id)
        try await waitUntilIdle(runner, id)

        #expect(runner.takeReturnedDraft(id) == ChatDraft(text: "", attachments: [note]))
        #expect(FileManager.default.fileExists(atPath: runner.attachmentStore.url(for: note).path))
    }

    @Test func deletingAChatAlsoRemovesTheFilesOfItsQueuedMessage() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let (runner, _) = fake.runner()
        let note = try runner.attachmentStore.importFile(
            try files.write(Data("x".utf8), named: "note.txt"))
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "hang"))
        try await waitFor { runner.activities[id]?.text == "partial" }
        runner.send("", attachments: [note], to: id)

        runner.delete(id)

        #expect(!FileManager.default.fileExists(atPath: runner.attachmentStore.url(for: note).path))
    }

    @Test func aRejectedFileFailsTheAnswerButKeepsItsText() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let (runner, _) = fake.runner()
        let note = try runner.attachmentStore.importFile(
            try files.write(Data("x".utf8), named: "note.txt"))
        let id = try #require(
            runner.startChat(agent: .claude, model: nil, text: "rejectfile", attachments: [note]))
        try await waitUntilIdle(runner, id)

        let answer = try #require(runner.chat(id)?.messages.last)
        #expect(answer.status == .failed)
        #expect(answer.errorMessage == ChatFailure.fileRejected(.claude, detail: "").message)
        #expect(answer.text == "I don't see a file.")
    }

    @Test func aRefusedRequestWithNoFilesShowsTheAPIsOwnWords() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (runner, _) = fake.runner()
        let id = try #require(runner.startChat(agent: .claude, model: nil, text: "rejectfile"))
        try await waitUntilIdle(runner, id)

        let answer = try #require(runner.chat(id)?.messages.last)
        #expect(
            answer.errorMessage
                == ChatFailure.other(
                    "API Error: a document in the conversation could not be processed and was "
                        + "removed."
                ).message)
    }

    @Test func onlyAnExplicitPruneRemovesUnreferencedFiles() throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let (first, _) = fake.runner()
        let draft = try first.attachmentStore.importFile(
            try AttachmentFixtures().write(Data("draft".utf8), named: "draft.txt"))
        let path = first.attachmentStore.url(for: draft).path

        // A second runner on the same folder, like a screenshot run beside the real app.
        let (second, _) = fake.runner()
        #expect(FileManager.default.fileExists(atPath: path))

        second.pruneAttachments()
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test func codexWithAScannedPDFFailsBeforeLaunching() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let (runner, _) = fake.runner()
        let scan = try runner.attachmentStore.importFile(try files.pdf(text: nil, named: "s.pdf"))

        let id = try #require(
            runner.startChat(agent: .codex, model: nil, text: "codex", attachments: [scan]))
        try await waitUntilIdle(runner, id)

        #expect(fake.argumentLog.isEmpty)
        #expect(
            runner.chat(id)?.messages.last?.errorMessage
                == ChatFailure.attachment(.pdfHasNoText("s.pdf")).message)
    }

    @Test func deletingAChatRemovesItsFilesAndLaunchPrunesOrphans() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let (runner, _) = fake.runner()
        let sent = try runner.attachmentStore.importFile(
            try files.write(Data("a".utf8), named: "a.txt"))
        let kept = try runner.attachmentStore.importFile(
            try files.write(Data("b".utf8), named: "b.txt"))
        let orphan = try runner.attachmentStore.importFile(
            try files.write(Data("c".utf8), named: "c.txt"))
        let gone = try #require(
            runner.startChat(agent: .claude, model: nil, text: "x", attachments: [sent]))
        let stays = try #require(
            runner.startChat(agent: .claude, model: nil, text: "y", attachments: [kept]))
        try await waitUntilIdle(runner, gone)
        try await waitUntilIdle(runner, stays)

        runner.delete(gone)
        let (reloaded, _) = fake.runner()
        reloaded.pruneAttachments()

        let exists = {
            FileManager.default.fileExists(atPath: reloaded.attachmentStore.url(for: $0).path)
        }
        #expect(!exists(sent))
        #expect(exists(kept))
        #expect(!exists(orphan))
    }

    @Test func aFileOverSixteenMegabytesOfBase64ReachesTheCLI() async throws {
        let fake = try ChatFakeCLI()
        defer { fake.remove() }
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let (runner, _) = fake.runner()
        var pdf = try Data(contentsOf: try files.pdf(text: "BIG", named: "seed.pdf"))
        pdf.append(Data(repeating: 0x20, count: 12 * 1024 * 1024))
        let big = try runner.attachmentStore.importFile(try files.write(pdf, named: "big.pdf"))

        let id = try #require(
            runner.startChat(agent: .claude, model: nil, text: "size", attachments: [big]))
        try await waitUntilIdle(runner, id, seconds: 30)

        #expect(fake.stdinLog[0].utf8.count > 16 * 1024 * 1024)
        #expect(runner.chat(id)?.messages.last?.text == "ok")
    }
}
