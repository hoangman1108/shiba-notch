import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import NotchCore

private enum ImageFixtures {
    /// A 2×2 image encoded as `type` with ImageIO, so the bytes are real.
    static func image(_ type: UTType) throws -> Data {
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(
            data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        let cgImage = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, cgImage, nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }
}

private struct TempFolder {
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("attach-" + UUID().uuidString.prefix(8), isDirectory: true)

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func file(_ name: String, _ data: Data) throws -> URL {
        let file = url.appendingPathComponent(name)
        try data.write(to: file)
        return file
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}

private func mode(_ path: String) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(atPath: path)
    return try #require(attributes[.posixPermissions] as? Int)
}

@Suite struct ImageFormatTests {
    @Test func sniffsByContentNotName() throws {
        #expect(ImageFormat.sniff(try ImageFixtures.image(.png)) == .png)
        #expect(ImageFormat.sniff(try ImageFixtures.image(.jpeg)) == .jpeg)
        #expect(ImageFormat.sniff(try ImageFixtures.image(.gif)) == .gif)
        #expect(ImageFormat.sniff(Data("RIFF\u{0}\u{0}\u{0}\u{0}WEBPVP8 ".utf8)) == .webp)
        #expect(ImageFormat.sniff(Data("RIFF\u{0}\u{0}\u{0}\u{0}WAVE".utf8)) == nil)
        #expect(ImageFormat.sniff(try ImageFixtures.image(.tiff)) == nil)
        #expect(ImageFormat.sniff(Data()) == nil)
    }
}

@Suite struct AttachmentIntakeTests {
    @Test func pastedPNGIsKeptAsIs() throws {
        let png = try ImageFixtures.image(.png)

        let attachment = try AttachmentIntake.attachment(forImageData: png).get()

        #expect(attachment.content == .imageData(png, .png))
        #expect(attachment.isImage)
    }

    @Test func screenshotTIFFIsConvertedToPNG() throws {
        let tiff = try ImageFixtures.image(.tiff)

        let attachment = try AttachmentIntake.attachment(forImageData: tiff).get()

        guard case let .imageData(data, format) = attachment.content else {
            Issue.record("expected image data")
            return
        }
        #expect(format == .png)
        #expect(ImageFormat.sniff(data) == .png)
    }

    @Test func bytesThatAreNoImageAreRefused() {
        let result = AttachmentIntake.attachment(forImageData: Data("hello".utf8))
        #expect(throws: AttachmentRejection.notAnImage) { try result.get() }
    }

    @Test func oversizedImageIsRefused() {
        var huge = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        huge.append(Data(count: AttachmentIntake.maxImageBytes))

        let result = AttachmentIntake.attachment(forImageData: huge, name: "big.png")

        #expect(throws: AttachmentRejection.imageTooLarge(name: "big.png", bytes: huge.count)) {
            try result.get()
        }
    }

    @Test func droppedImageFileIsReadNowAndOtherFilesGoByPath() throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let png = try ImageFixtures.image(.png)
        let image = try folder.file("shot one.png", png)
        let log = try folder.file("build.log", Data("x".utf8))

        let imageAttachment = try AttachmentIntake.attachment(forFile: image).get()
        let fileAttachment = try AttachmentIntake.attachment(forFile: log).get()

        #expect(imageAttachment.content == .imageData(png, .png))
        #expect(imageAttachment.name == "shot one.png")
        #expect(fileAttachment.content == .file(log.standardizedFileURL))
        #expect(!fileAttachment.isImage)
    }

    @Test func anImageThatCannotBeConvertedGoesByPath() throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let svg = try folder.file(
            "logo.svg", Data("<svg xmlns='http://www.w3.org/2000/svg'/>".utf8))

        let attachment = try AttachmentIntake.attachment(forFile: svg).get()

        #expect(attachment.content == .file(svg.standardizedFileURL))
        #expect(attachment.name == "logo.svg")
    }

    @Test func aRefusedFileTakesNoRoomAndTheRestAreRefusedOnceFull() throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let first = try folder.file("a.txt", Data("a".utf8))
        let second = try folder.file("b.txt", Data("b".utf8))

        let results = AttachmentIntake.attachments(
            forFiles: [folder.url, first, second], room: 1)

        #expect(results.map { try? $0.get().name } == [nil, "a.txt", nil])
        #expect(throws: AttachmentRejection.tooMany(limit: AttachmentIntake.maxAttachments)) {
            try results[2].get()
        }
    }

    @Test func aWaitingFileFollowsItsMove() {
        let old = URL(fileURLWithPath: "/Users/acme/report.zip")
        let new = URL(fileURLWithPath: "/Users/acme/final.zip")
        let moved = ReplyAttachment(content: .file(old), name: "report.zip")
        let other = ReplyAttachment(
            content: .file(URL(fileURLWithPath: "/Users/acme/a.txt")), name: "a.txt")
        var waiting = [moved, other]

        waiting.relocate([ShelfMove(from: old, to: new)])

        #expect(
            waiting == [
                ReplyAttachment(id: moved.id, content: .file(new), name: "final.zip"), other,
            ])
    }

    @Test func oversizedImageFileIsRefusedBeforeReading() throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let big = try folder.file("big.jpg", Data(count: AttachmentIntake.maxImageBytes + 1))

        #expect(throws: AttachmentRejection.imageTooLarge(
            name: "big.jpg", bytes: AttachmentIntake.maxImageBytes + 1)
        ) { try AttachmentIntake.attachment(forFile: big).get() }
    }

    @Test func foldersMissingFilesAndLineBreaksAreRefused() throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let missing = folder.url.appendingPathComponent("gone.txt")
        let broken = try folder.file("a\nb.txt", Data("x".utf8))

        #expect(throws: AttachmentRejection.notAFile(name: folder.url.lastPathComponent)) {
            try AttachmentIntake.attachment(forFile: folder.url).get()
        }
        #expect(throws: AttachmentRejection.unreadable(name: "gone.txt")) {
            try AttachmentIntake.attachment(forFile: missing).get()
        }
        #expect(throws: AttachmentRejection.lineBreakInPath(name: "a\nb.txt")) {
            try AttachmentIntake.attachment(forFile: broken).get()
        }
    }

    @Test func mergeStopsAtTheLimitAndReportsItOnce() {
        let file = ReplyAttachment(content: .file(URL(fileURLWithPath: "/tmp/a")), name: "a")
        let existing = Array(repeating: file, count: AttachmentIntake.maxAttachments - 1)
        let incoming: [Result<ReplyAttachment, AttachmentRejection>] = [
            .success(file), .failure(.notAnImage), .success(file), .success(file),
        ]

        let merged = AttachmentIntake.merge(incoming, into: existing)

        #expect(merged.attachments.count == AttachmentIntake.maxAttachments)
        #expect(merged.rejections == [
            .notAnImage, .tooMany(limit: AttachmentIntake.maxAttachments),
        ])
    }

    @Test(arguments: [
        (true, false, true, AttachmentIntake.PasteAction.attach),
        (true, true, true, .attach),
        (false, true, false, .attach),
        (false, true, true, .pasteText),
        (false, false, true, .pasteText),
        (false, false, false, .pasteText),
    ])
    func pasteGoesToAttachmentsOnlyWithoutText(
        files: Bool, image: Bool, text: Bool, expected: AttachmentIntake.PasteAction
    ) {
        #expect(
            AttachmentIntake.pasteAction(hasFileURLs: files, hasImage: image, hasText: text)
                == expected)
    }
}

@Suite struct ReplyAttachmentStoreTests {
    @Test func imagesAreCopiedPrivatelyAndFilesKeepTheirPath() throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let store = ReplyAttachmentStore(root: folder.url.appendingPathComponent("Attachments"))
        let png = try ImageFixtures.image(.png)
        let attachments = [
            ReplyAttachment(content: .imageData(png, .png), name: "Pasted image"),
            ReplyAttachment(content: .file(URL(fileURLWithPath: "/tmp/build.log")), name: "b"),
        ]

        let sent = try store.save(attachments, sessionId: "session-1")

        #expect(sent.count == 2)
        let image = try #require(sent.first)
        #expect(image.kind == .image)
        #expect(image.path.hasPrefix(store.root.appendingPathComponent("session-1").path + "/"))
        #expect(image.path.hasSuffix(".png"))
        #expect(FileManager.default.contents(atPath: image.path) == png)
        #expect(try mode(image.path) == 0o600)
        #expect(try mode(store.root.path) == 0o700)
        #expect(try mode(store.root.appendingPathComponent("session-1").path) == 0o700)
        #expect(sent.last == SentAttachment(kind: .file, path: "/tmp/build.log"))
    }

    @Test func anExistingLooseRootIsTightened() throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let root = folder.url.appendingPathComponent("Attachments")
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        let store = ReplyAttachmentStore(root: root)

        _ = try store.save(
            [ReplyAttachment(content: .imageData(try ImageFixtures.image(.png), .png), name: "p")],
            sessionId: "s")

        #expect(try mode(root.path) == 0o700)
    }

    @Test(arguments: ["..", "../escape", "a/b", ""])
    func sessionIdCannotLeaveTheRoot(sessionId: String) {
        let store = ReplyAttachmentStore(root: URL(fileURLWithPath: "/tmp/root"))

        let folder = store.folderURL(for: sessionId)

        #expect(folder.deletingLastPathComponent().standardizedFileURL.path == "/tmp/root")
        #expect(!folder.lastPathComponent.contains("/"))
        #expect(folder.lastPathComponent != ".." && folder.lastPathComponent != ".")
    }

    @Test func staleSessionFoldersAreRemovedAndRecentOnesKept() throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let store = ReplyAttachmentStore(root: folder.url)
        let png = try ImageFixtures.image(.png)
        let image = [ReplyAttachment(content: .imageData(png, .png), name: "p")]
        let old = try store.save(image, sessionId: "old")
        let recent = try store.save(image, sessionId: "recent")
        let now = Date()
        let oldFolder = store.folderURL(for: "old")
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-8 * 86_400)], ofItemAtPath: old[0].path)
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-8 * 86_400)], ofItemAtPath: oldFolder.path)

        store.removeStale(olderThan: now.addingTimeInterval(-7 * 86_400))

        #expect(!FileManager.default.fileExists(atPath: oldFolder.path))
        #expect(FileManager.default.fileExists(atPath: recent[0].path))
    }

    @Test func staleCleanupOfAMissingRootIsANoOp() {
        let store = ReplyAttachmentStore(root: URL(fileURLWithPath: "/tmp/no-such-\(UUID())"))
        store.removeStale(olderThan: Date())
    }

    @Test func removeFilesDeletesOnlyThatSession() throws {
        let folder = try TempFolder()
        defer { folder.remove() }
        let store = ReplyAttachmentStore(root: folder.url)
        let png = try ImageFixtures.image(.png)
        let image = [ReplyAttachment(content: .imageData(png, .png), name: "p")]
        let kept = try store.save(image, sessionId: "keep")
        let gone = try store.save(image, sessionId: "gone")

        store.removeFiles(sessionId: "gone")

        #expect(FileManager.default.fileExists(atPath: kept[0].path))
        #expect(!FileManager.default.fileExists(atPath: gone[0].path))
    }
}

@Suite struct ReplyMessageTests {
    @Test func textThenOneLinePerAttachment() {
        let message = ReplyMessage.compose(
            text: "  does this look right?\n",
            attachments: [
                SentAttachment(kind: .image, path: "/Users/me/Library/Application Support/a.png"),
                SentAttachment(kind: .file, path: "/tmp/build.log"),
            ])

        #expect(message == """
            does this look right?
            Image: /Users/me/Library/Application Support/a.png
            File: /tmp/build.log
            """)
    }

    @Test func attachmentsAloneHaveNoBlankFirstLine() {
        let message = ReplyMessage.compose(
            text: " ", attachments: [SentAttachment(kind: .image, path: "/a.png")])
        #expect(message == "Image: /a.png")
    }

    @Test func textAloneIsUnchanged() {
        #expect(ReplyMessage.compose(text: "make it purple", attachments: []) == "make it purple")
    }
}
