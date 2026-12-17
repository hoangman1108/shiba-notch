import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import NotchCore

@Suite struct ChatAttachmentImportTests {
    @Test func pngIsKeptAsItIs() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let source = try files.image(.png, named: "shot, final.png")

        let attachment = try store.importFile(source)

        #expect(attachment.kind == .image)
        #expect(attachment.name == "shot, final.png")
        #expect(attachment.storedName == "\(attachment.id.uuidString).png")
        #expect(try Data(contentsOf: store.url(for: attachment)) == Data(contentsOf: source))
    }

    @Test(arguments: [UTType.heic, .tiff, .bmp])
    func imagesNeitherCLITakesBecomePNG(type: UTType) throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let source = try files.image(type, named: "photo.\(type.preferredFilenameExtension!)")

        let attachment = try store.importFile(source)

        #expect(attachment.kind == .image)
        #expect(attachment.storedName.hasSuffix(".png"))
        let stored = try Data(contentsOf: store.url(for: attachment))
        #expect(stored.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(attachment.byteCount == stored.count)
    }

    @Test func pdfAndTextFilesAreRecognisedByTheirBytes() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let pdf = try store.importFile(try files.pdf(text: "PINEAPPLE", named: "spec.bin"))
        let code = try store.importFile(
            try files.write(Data("let x = 1\n".utf8), named: "main.swift"))

        #expect(pdf.kind == .pdf)
        #expect(pdf.storedName.hasSuffix(".pdf"))
        #expect(code.kind == .text)
        #expect(code.name == "main.swift")
        #expect(code.storedName.hasSuffix(".txt"))
    }

    @Test func filesBothCLIsWouldDropSilentlyAreRefusedUpFront() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let binary = try files.write(Data([0x00, 0x01, 0xFF, 0x00]), named: "blob.dat")
        // Valid UTF-8 that is still binary: a NUL byte inside.
        let utf8Binary = try files.write(Data("ELF\u{0}\u{1}abc".utf8), named: "a.out")
        let empty = try files.write(Data(), named: "empty.txt")
        let longText = try files.write(
            Data(repeating: 0x61, count: ChatAttachmentStore.textLimit + 1), named: "log.txt")
        let brokenPDF = try files.write(Data("%PDF-1.7 not really".utf8), named: "broken.pdf")
        let missing = files.folder.appendingPathComponent("gone.png")

        #expect(throws: ChatAttachmentError.unsupported("blob.dat")) {
            try store.importFile(binary)
        }
        #expect(throws: ChatAttachmentError.unsupported("a.out")) {
            try store.importFile(utf8Binary)
        }
        #expect(throws: ChatAttachmentError.empty("empty.txt")) { try store.importFile(empty) }
        #expect(
            throws: ChatAttachmentError.tooLarge("log.txt", limit: ChatAttachmentStore.textLimit)
        ) {
            try store.importFile(longText)
        }
        #expect(throws: ChatAttachmentError.unreadable("broken.pdf")) {
            try store.importFile(brokenPDF)
        }
        #expect(throws: ChatAttachmentError.unreadable("gone.png")) {
            try store.importFile(missing)
        }
        let stored = try? FileManager.default.contentsOfDirectory(atPath: store.directory.path)
        #expect((stored ?? []).isEmpty)
    }

    @Test func aMessageIsCheckedBeforeItIsSent() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let scan = try store.importFile(try files.pdf(text: nil, named: "scan.pdf"))
        let typed = try store.importFile(try files.pdf(text: "WORDS", named: "typed.pdf"))
        let huge = ChatAttachment(
            kind: .image, name: "big.png", storedName: "big.png",
            byteCount: ChatAttachmentStore.messageLimit - 1)

        #expect(store.problem(with: [scan], agent: .claude) == nil)
        #expect(store.problem(with: [scan], agent: .codex) == .pdfHasNoText("scan.pdf"))
        #expect(store.problem(with: [typed], agent: .codex) == nil)
        #expect(store.problem(with: [huge], agent: .claude) == nil)
        #expect(
            store.problem(with: [huge, typed], agent: .claude)
                == .messageTooLarge(limit: ChatAttachmentStore.messageLimit))
    }

    @Test func aConvertedPhotoIsStoredUpright() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        // 8x4 pixels with EXIF orientation 6 (rotate 90° clockwise): upright it is 4x8.
        let tiff = try files.image(
            .tiff, named: "portrait.tiff", width: 8, height: 4, orientation: 6)

        let stored = try store.importFile(tiff)

        let source = try #require(CGImageSourceCreateWithURL(store.url(for: stored) as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(stored.kind == .image)
        #expect(image.width == 4)
        #expect(image.height == 8)
    }

    @Test func aThumbnailIsUprightAndJustCoversItsFrame() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        // Stored as JPEG keeps the EXIF orientation, unlike the PNG a TIFF is converted to.
        let photo = try store.importFile(
            try files.image(.jpeg, named: "p.jpg", width: 400, height: 200, orientation: 6))

        #expect(store.pixelSize(of: photo) == CGSize(width: 200, height: 400))
        // A 36x36 crop of a 1:2 portrait needs the short side, 36, so the long side is 72.
        let thumbnail = try #require(
            store.thumbnail(for: photo, filling: CGSize(width: 36, height: 36)))
        #expect(thumbnail.width == 36)
        #expect(thumbnail.height == 72)
    }

    @Test func aThumbnailOfAPanoramaStaysWithinTheCap() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let wide = try store.importFile(
            try files.image(.png, named: "w.png", width: 4000, height: 100))

        let thumbnail = try #require(
            store.thumbnail(for: wide, filling: CGSize(width: 384, height: 192)))

        #expect(thumbnail.width == ChatAttachmentStore.thumbnailPixelCap)
    }

    @Test func onlyAnImageThatStillExistsHasAThumbnail() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let note = try store.importFile(try files.write(Data("x".utf8), named: "n.txt"))
        let photo = try store.importFile(try files.image(.png, named: "p.png"))
        store.discard([photo])
        let frame = CGSize(width: 36, height: 36)

        #expect(store.thumbnail(for: note, filling: frame) == nil)
        #expect(store.thumbnail(for: photo, filling: frame) == nil)
        #expect(store.pixelSize(of: photo) == nil)
    }

    @Test func aFileOverEveryLimitIsRefusedBeforeItIsRead() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let huge = files.folder.appendingPathComponent("huge.pdf")
        // Sparse: the size is 2 GB but nothing is written, so a read would be slow and wasteful.
        FileManager.default.createFile(atPath: huge.path, contents: nil)
        let handle = try FileHandle(forWritingTo: huge)
        try handle.truncate(atOffset: 2 * 1024 * 1024 * 1024)
        try handle.close()

        #expect(throws: ChatAttachmentError.tooLarge("huge.pdf", limit: 15 * 1024 * 1024)) {
            try store.importFile(huge)
        }
    }

    @Test func aStoredNameNeverLeavesTheAttachmentsFolder() {
        let store = ChatAttachmentStore(directory: URL(fileURLWithPath: "/tmp/store"))
        let sneaky = ChatAttachment(
            kind: .text, name: "x", storedName: "../../etc/hosts", byteCount: 1)

        #expect(store.url(for: sneaky).path == "/tmp/store/hosts")
    }

    @Test func pruneKeepsOnlyFilesAChatRefersTo() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let kept = try store.importFile(try files.write(Data("a".utf8), named: "a.txt"))
        let orphan = try store.importFile(try files.write(Data("b".utf8), named: "b.txt"))

        store.prune(keeping: [kept.storedName])

        #expect(FileManager.default.fileExists(atPath: store.url(for: kept).path))
        #expect(!FileManager.default.fileExists(atPath: store.url(for: orphan).path))
    }
}

@Suite struct ChatPayloadTests {
    private func content(of line: Data) throws -> [[String: Any]] {
        let object = try #require(try JSONSerialization.jsonObject(with: line) as? [String: Any])
        #expect(object["type"] as? String == "user")
        let message = try #require(object["message"] as? [String: Any])
        return try #require(message["content"] as? [[String: Any]])
    }

    @Test func claudeLineIsOneJSONLineWithFilesBeforeTheText() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let image = try store.importFile(try files.image(.png, named: "a.png"))
        let pdf = try store.importFile(try files.pdf(text: "PINEAPPLE", named: "b.pdf"))
        let code = try store.importFile(
            try files.write(Data("print(\"hi\")\n".utf8), named: "c.py"))

        let line = try ChatPayload.claudeLine(
            text: "--what are these?\nall three", attachments: [image, pdf, code], store: store)

        #expect(line.last == 0x0A)
        #expect(line.dropLast().contains(0x0A) == false)
        let blocks = try content(of: line)
        #expect(blocks.map { $0["type"] as? String } == ["image", "document", "document", "text"])
        let imageSource = try #require(blocks[0]["source"] as? [String: String])
        #expect(imageSource["media_type"] == "image/png")
        #expect(
            Data(base64Encoded: imageSource["data"] ?? "")
                == (try Data(contentsOf: store.url(for: image))))
        let pdfSource = try #require(blocks[1]["source"] as? [String: String])
        #expect(pdfSource["media_type"] == "application/pdf")
        #expect(blocks[1]["title"] as? String == "b.pdf")
        let textSource = try #require(blocks[2]["source"] as? [String: String])
        #expect(
            textSource == ["type": "text", "media_type": "text/plain", "data": "print(\"hi\")\n"])
        #expect(blocks[3]["text"] as? String == "--what are these?\nall three")
    }

    @Test func claudeLineWithoutFilesIsPlainContent() throws {
        let store = ChatAttachmentStore(directory: URL(fileURLWithPath: "/nonexistent"))
        let line = try ChatPayload.claudeLine(text: "hi", attachments: [], store: store)
        let object = try JSONSerialization.jsonObject(with: line) as? [String: Any]
        let message = object?["message"] as? [String: Any]
        #expect(message?["content"] as? String == "hi")
    }

    @Test func fileOnlyMessageStillSaysSomething() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let image = try store.importFile(try files.image(.png, named: "a.png"))

        let blocks = try content(
            of: ChatPayload.claudeLine(text: "", attachments: [image], store: store))
        let codex = try ChatPayload.codexInput(text: "", attachments: [image], store: store)

        #expect(blocks.last?["text"] as? String == "Here is the attached file.")
        #expect(codex.prompt == "Here is the attached file.")
    }

    @Test func codexGetsImagePathsAndInlinedText() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let image = try store.importFile(try files.image(.jpeg, named: "a.jpg"))
        let pdf = try store.importFile(try files.pdf(text: "PINEAPPLE", named: "spec.pdf"))
        let note = try store.importFile(try files.write(Data("TURQUOISE\n".utf8), named: "n.md"))

        let input = try ChatPayload.codexInput(
            text: "what's the code word?", attachments: [image, pdf, note], store: store)

        #expect(input.images == [store.url(for: image)])
        #expect(input.images.allSatisfy { $0.path.hasPrefix("/") && !$0.path.contains(",") })
        #expect(input.prompt.contains("<file name=\"spec.pdf\">\nPINEAPPLE"))
        #expect(input.prompt.contains("<file name=\"n.md\">\nTURQUOISE\n\n</file>"))
        #expect(input.prompt.hasSuffix("what's the code word?"))
    }

    @Test func codexRefusesAPDFWithNoText() throws {
        let files = try AttachmentFixtures()
        defer { files.remove() }
        let store = ChatAttachmentStore(directory: files.folder.appendingPathComponent("store"))
        let scan = try store.importFile(try files.pdf(text: nil, named: "scan.pdf"))

        #expect(throws: ChatAttachmentError.pdfHasNoText("scan.pdf")) {
            try ChatPayload.codexInput(text: "read it", attachments: [scan], store: store)
        }
    }

    @Test func codexImagesGoBeforeResumeInTheEqualsForm() {
        let workspace = URL(fileURLWithPath: "/tmp/ws")
        let images = [URL(fileURLWithPath: "/a/1.png"), URL(fileURLWithPath: "/a/2.png")]
        let first = ChatCommand.codexArguments(
            threadID: nil, model: nil, directory: workspace, images: images)
        let next = ChatCommand.codexArguments(
            threadID: "t1", model: "gpt-5.5", directory: workspace, images: images)

        #expect(first.suffix(3) == ["--image=/a/1.png", "--image=/a/2.png", "-"])
        #expect(next.suffix(5) == ["--image=/a/1.png", "--image=/a/2.png", "resume", "t1", "-"])
        #expect(!first.contains("-i"))
    }
}

@Suite struct ChatAttachmentModelTests {
    /// A chat file exactly as the first Chat release wrote it, before attachments existed.
    @Test func chatFilesWithoutAttachmentsStillLoad() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("chat-old-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
        let json = """
            {
              "agent" : "claude", "createdAt" : "2026-12-17T10:00:00.123Z", "id" : "\(id)",
              "messages" : [
                { "at" : "2026-12-17T10:00:00.123Z", "id" : "7F9619FF-8B86-D011-B42D-00C04FC964FF",
                  "role" : "user", "status" : "done", "text" : "hi" },
                { "at" : "2026-12-17T10:00:02.5Z", "id" : "8F9619FF-8B86-D011-B42D-00C04FC964FF",
                  "role" : "assistant", "status" : "done", "text" : "hello" }
              ],
              "model" : "sonnet", "sessionID" : "abc", "sessionStarted" : true,
              "updatedAt" : "2026-12-17T10:00:02.5Z"
            }
            """
        try Data(json.utf8).write(to: folder.appendingPathComponent("\(id).json"))

        let loaded = ChatStore(directory: folder).loadAll()

        #expect(loaded.unreadable.isEmpty)
        #expect(loaded.chats.first?.messages.map(\.text) == ["hi", "hello"])
        #expect(loaded.chats.first?.messages.first?.attachments == nil)
    }

    @Test func titleFallsBackToTheFirstFileName() {
        var chat = Chat(agent: .claude, model: nil, createdAt: .now)
        let file = ChatAttachment(kind: .pdf, name: "spec.pdf", storedName: "x.pdf", byteCount: 1)
        chat.messages = [ChatMessage(role: .user, text: "", attachments: [file], at: .now)]
        #expect(chat.title == "spec.pdf")
    }

    @Test func draftsJoinTextAndKeepFilesInOrder() {
        let a = ChatAttachment(kind: .text, name: "a", storedName: "a.txt", byteCount: 1)
        let b = ChatAttachment(kind: .text, name: "b", storedName: "b.txt", byteCount: 1)
        let joined = ChatDraft(text: "one", attachments: [a])
            .appending(ChatDraft(text: "", attachments: [b]))
            .appending(ChatDraft(text: "two"))
        #expect(joined == ChatDraft(text: "one\n\ntwo", attachments: [a, b]))
        #expect(ChatDraft(text: " \n").isEmpty)
        #expect(!ChatDraft(text: "", attachments: [a]).isEmpty)
    }

    @Test func claudeRejectedFileLineIsAFileFailure() {
        let line =
            #"{"type":"assistant","error":"invalid_request","message":{"model":"<synthetic>","#
            + #""content":[{"type":"text","text":"API Error: a document in the conversation "#
            + #"could not be processed and was removed. Re-read the file with a different "#
            + #"approach if you still need it."}]}}"#
        #expect(
            ChatStreamParser.parse(line, agent: .claude, model: nil)
                == [
                    .failure(
                        .fileRejected(
                            .claude,
                            detail: "API Error: a document in the conversation could not be "
                                + "processed and was removed. Re-read the file with a different "
                                + "approach if you still need it."))
                ])
    }
}
