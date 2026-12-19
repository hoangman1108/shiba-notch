import Foundation
import Testing
import UniformTypeIdentifiers

@testable import NotchCore

private let megabyte = 1024 * 1024

private func file(
    _ name: String, _ byteCount: Int = 1_000, isRegularFile: Bool = true
) -> ShelfSendFile {
    let url = URL(fileURLWithPath: "/Users/acme/\(name)")
    return ShelfSendFile(
        url: url, type: UTType(filenameExtension: url.pathExtension), byteCount: byteCount,
        isRegularFile: isRegularFile)
}

private func chatPlan(_ files: ShelfSendFile..., draftBytes: Int = 0) -> ShelfSendPlan {
    ShelfSendPlan(files, to: .chat(draftBytes: draftBytes))
}

private func replyPlan(_ files: [ShelfSendFile], existing: Int = 0) -> ShelfSendPlan {
    ShelfSendPlan(files, to: .reply(existingCount: existing))
}

extension ShelfSendPlan {
    fileprivate var goingNames: [String] { going.map(\.lastPathComponent) }
    fileprivate var refusedNames: [String] { refused.map(\.url.lastPathComponent) }
    fileprivate var reasons: [Reason] { refused.map(\.reason) }
}

@Suite struct ShelfSendPlanChatTests {
    @Test func onlyImagesPDFsAndTextGo() {
        let plan = chatPlan(
            file("hero.png"), file("home.dmg"), file("brief.pdf"), file("icons.zip"),
            file("notes.txt"))
        #expect(plan.goingNames == ["hero.png", "brief.pdf", "notes.txt"])
        #expect(plan.reasons == [.chat(.unsupported("home.dmg")), .chat(.unsupported("icons.zip"))])
    }

    @Test(arguments: ["clip.mov", "song.mp3", "backup.tar.gz", "Installer.iso"])
    func refusesMediaAndArchives(name: String) {
        #expect(chatPlan(file(name)).reasons == [.chat(.unsupported(name))])
    }

    /// Chat reads what a file holds, so a name that doesn't settle it must not be refused here.
    /// macOS calls `.ts` an MPEG-2 video.
    @Test(arguments: ["Makefile", "app.ts", "view.tsx", "main.swift", "data.json", "x.unknownext"])
    func letsThroughWhatMayBeText(name: String) {
        #expect(chatPlan(file(name)).goingNames == [name])
    }

    @Test func refusesAFolderAndAnEmptyFile() {
        let plan = chatPlan(file("assets", isRegularFile: false), file("empty.txt", 0))
        #expect(plan.reasons == [.chat(.unsupported("assets")), .chat(.empty("empty.txt"))])
    }

    @Test(arguments: [
        ("a.png", ChatAttachmentStore.imageLimit), ("a.pdf", ChatAttachmentStore.pdfLimit),
        ("a.txt", ChatAttachmentStore.textLimit),
    ])
    func eachKindHasItsOwnLimit(name: String, limit: Int) {
        #expect(chatPlan(file(name, limit)).goingNames == [name])
        #expect(
            chatPlan(file(name, limit + 1)).reasons == [.chat(.tooLarge(name, limit: limit))])
    }

    @Test func leavesOutTheFileThatPassesTheTotalAndTriesTheNext() {
        let plan = chatPlan(
            file("1.pdf", 12 * megabyte), file("2.pdf", 12 * megabyte), file("3.png", megabyte))
        #expect(plan.goingNames == ["1.pdf", "3.png"])
        #expect(
            plan.reasons
                == [.chat(.overMessageLimit("2.pdf", limit: ChatAttachmentStore.messageLimit))])
    }

    @Test func exactlyTheTotalStillFits() {
        let plan = chatPlan(file("1.png", 10 * megabyte), file("2.png", 10 * megabyte))
        #expect(plan.goingNames == ["1.png", "2.png"])
    }

    @Test func countsTheFilesAlreadyInTheDraft() {
        let plan = chatPlan(file("1.png", 2 * megabyte), draftBytes: 19 * megabyte)
        #expect(plan.going.isEmpty)
        #expect(plan.refused.first?.reason.message == "1.png would take this message over 20 MB.")
    }

    @Test func saysWhyInPlainWords() {
        #expect(
            chatPlan(file("assets", isRegularFile: false)).refused.first?.reason.message
                == "assets isn't an image, PDF or text file, so Chat can't take it.")
    }
}

@Suite struct ShelfSendPlanReplyTests {
    @Test func sendsAnyRegularFileByPath() {
        let plan = replyPlan([file("home.dmg", 900 * megabyte), file("icons.zip"), file("a.mov")])
        #expect(plan.goingNames == ["home.dmg", "icons.zip", "a.mov"])
        #expect(plan.refused.isEmpty)
    }

    @Test func stopsAtTheAttachmentCap() {
        let plan = replyPlan((1...4).map { file("\($0).txt") }, existing: 4)
        #expect(plan.goingNames == ["1.txt", "2.txt"])
        #expect(plan.refusedNames == ["3.txt", "4.txt"])
        #expect(plan.reasons.allSatisfy { $0 == .reply(.tooMany(limit: 6)) })
    }

    @Test func nothingGoesIntoAFullReply() {
        #expect(replyPlan([file("a.txt")], existing: 6).going.isEmpty)
    }

    @Test func aRefusedFileTakesNoPlace() {
        let plan = replyPlan(
            [file("assets", isRegularFile: false), file("a.txt")], existing: 5)
        #expect(plan.goingNames == ["a.txt"])
        #expect(plan.reasons == [.reply(.notAFile(name: "assets"))])
    }

    @Test func refusesAnImageOverTheLimit() {
        let limit = AttachmentIntake.maxImageBytes
        let plan = replyPlan([file("ok.png", limit), file("huge.png", limit + 1)])
        #expect(plan.goingNames == ["ok.png"])
        #expect(plan.reasons == [.reply(.imageTooLarge(name: "huge.png", bytes: limit + 1))])
    }

    @Test func refusesAPathWithALineBreak() {
        #expect(
            replyPlan([file("a\nb.txt")]).reasons
                == [.reply(.lineBreakInPath(name: "a\nb.txt"))])
    }
}

/// The plan runs before the panel switches and the intake after it, so they must agree.
@Suite struct ShelfSendPlanAgreementTests {
    @Test func replyPlanMatchesTheIntake() throws {
        let fixtures = try AttachmentFixtures()
        defer { fixtures.remove() }
        let folder = fixtures.folder.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let urls = [
            try fixtures.image(.png, named: "a.png"),
            try fixtures.write(Data([0, 1, 2]), named: "b.dmg"),
            folder,
            try fixtures.write(Data("hi".utf8), named: "c.txt"),
        ]
        let waiting = (1...4).map {
            ReplyAttachment(content: .file(URL(fileURLWithPath: "/\($0)")), name: "\($0)")
        }
        let plan = replyPlan(urls.compactMap(ShelfSendFile.init(reading:)), existing: 4)
        let merged = AttachmentIntake.merge(
            urls.map(AttachmentIntake.attachment(forFile:)), into: waiting)

        #expect(plan.goingNames == merged.attachments.dropFirst(4).map(\.name))
        #expect(plan.reasons == merged.rejections.map { .reply($0) })
    }

    @Test func chatTakesEveryFileThePlanSends() throws {
        let fixtures = try AttachmentFixtures()
        defer { fixtures.remove() }
        let store = ChatAttachmentStore(directory: fixtures.folder.appendingPathComponent("store"))
        let text = Data("let a = 1\n".utf8)
        let urls = [
            try fixtures.image(.png, named: "a.png"),
            try fixtures.pdf(text: "hello", named: "b.pdf"),
            try fixtures.write(text, named: "app.ts"),
            try fixtures.write(text, named: "Makefile"),
            try fixtures.write(text, named: "Info.plist"),
        ]
        let plan = ShelfSendPlan(
            urls.compactMap(ShelfSendFile.init(reading:)), to: .chat(draftBytes: 0))
        #expect(plan.going == urls)
        for url in plan.going { _ = try store.importFile(url) }
    }

    @Test func aMissingFileHasNoFacts() {
        #expect(ShelfSendFile(reading: URL(fileURLWithPath: "/nowhere/gone.png")) == nil)
    }
}

@Suite struct AttachNoticeTests {
    @Test func saysNothingWhenEverythingWentIn() {
        #expect(AttachNotice.text(attached: 3, reasons: []) == nil)
    }

    @Test func saysBothWhatWentInAndWhatDidNot() {
        #expect(AttachNotice.text(attached: 3, reasons: ["No dmg."]) == "3 attached. No dmg.")
    }

    @Test func leavesOutTheCountWhenNothingWentIn() {
        #expect(AttachNotice.text(attached: 0, reasons: ["No dmg."]) == "No dmg.")
    }

    @Test func saysASharedReasonOnce() {
        #expect(
            AttachNotice.text(attached: 2, reasons: ["Full.", "Full.", "Full."])
                == "2 attached. Full.")
    }

    @Test func countsTheReasonsItDoesNotSpellOut() {
        #expect(
            AttachNotice.text(attached: 0, reasons: ["A.", "B.", "C."])
                == "A. B. 1 more file was refused too.")
        #expect(
            AttachNotice.text(attached: 0, reasons: ["A.", "B.", "C.", "D.", "A."])
                == "A. B. 2 more files were refused too.")
    }

    @Test func endsWithTheNote() {
        #expect(
            AttachNotice.text(attached: 1, reasons: [], note: "Skipped 1 missing file.")
                == "1 attached. Skipped 1 missing file.")
    }
}
