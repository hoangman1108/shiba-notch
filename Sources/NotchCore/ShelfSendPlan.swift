import Foundation
import UniformTypeIdentifiers

/// What can be told about a shelf file without opening it.
public struct ShelfSendFile: Equatable, Sendable {
    public let url: URL
    /// From the extension, as `AttachmentIntake` reads it; nil when it has none.
    public let type: UTType?
    public let byteCount: Int
    public let isRegularFile: Bool

    public init(url: URL, type: UTType?, byteCount: Int, isRegularFile: Bool) {
        self.url = url
        self.type = type
        self.byteCount = byteCount
        self.isRegularFile = isRegularFile
    }

    /// Nil when the file is gone.
    public init?(reading url: URL) {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
        self.init(
            url: url, type: UTType(filenameExtension: url.pathExtension),
            byteCount: values.fileSize ?? 0, isRegularFile: values.isRegularFile == true)
    }

    var name: String { url.lastPathComponent }
}

/// Which shelf files a chat or a reply will take, and why it won't take the others. Copies and
/// opens nothing, so it can run before the panel leaves the Shelf.
public struct ShelfSendPlan: Equatable, Sendable {
    public enum Target: Equatable, Sendable {
        /// `draftBytes` are the files already waiting in the chat's field.
        case chat(draftBytes: Int)
        case reply(existingCount: Int)
    }

    public enum Reason: Equatable, Sendable {
        case chat(ChatAttachmentError)
        case reply(AttachmentRejection)

        public var message: String {
            switch self {
            case .chat(let error): error.message
            case .reply(let rejection): rejection.localizedDescription
            }
        }
    }

    public struct Refusal: Equatable, Sendable {
        public let url: URL
        public let reason: Reason
    }

    public private(set) var going: [URL] = []
    public private(set) var refused: [Refusal] = []

    public init(_ files: [ShelfSendFile], to target: Target) {
        switch target {
        case .chat(let draftBytes): planChat(files, draftBytes: draftBytes)
        case .reply(let existingCount): planReply(files, existingCount: existingCount)
        }
    }

    /// Each file is measured against the draft alone: one that goes here can still be refused
    /// when it is read, so it must not take another's place. The import keeps the total.
    private mutating func planChat(_ files: [ShelfSendFile], draftBytes: Int) {
        let limit = ChatAttachmentStore.messageLimit
        for file in files {
            if let error = Self.chatProblem(file) {
                refuse(file, .chat(error))
            } else if draftBytes + file.byteCount > limit {
                refuse(file, .chat(.overMessageLimit(file.name, limit: limit)))
            } else {
                going.append(file.url)
            }
        }
    }

    private static func chatProblem(_ file: ShelfSendFile) -> ChatAttachmentError? {
        guard file.isRegularFile else { return .unsupported(file.name) }
        if let type = file.type, isKnownUnsupported(type) { return .unsupported(file.name) }
        if file.byteCount == 0 { return .empty(file.name) }
        let limit = chatLimit(for: file.type)
        return file.byteCount > limit ? .tooLarge(file.name, limit: limit) : nil
    }

    private static func chatLimit(for type: UTType?) -> Int {
        guard let type else { return ChatAttachmentStore.largestLimit }
        if type.conforms(to: .image) { return ChatAttachmentStore.imageLimit }
        if type.conforms(to: .pdf) { return ChatAttachmentStore.pdfLimit }
        if type.conforms(to: .text) { return ChatAttachmentStore.textLimit }
        return ChatAttachmentStore.largestLimit
    }

    /// Whether `ChatAttachmentStore.importFile`, which goes by the bytes, is sure to refuse this
    /// type. When in doubt the file goes, and the import has the last word.
    static func isKnownUnsupported(_ type: UTType) -> Bool {
        // macOS takes TypeScript's .ts for an MPEG-2 video.
        if type.conforms(to: .mpeg2TransportStream) { return false }
        return [UTType.archive, .diskImage, .audiovisualContent].contains { type.conforms(to: $0) }
    }

    /// As in `planChat`: `AttachmentIntake` counts the files that got in.
    private mutating func planReply(_ files: [ShelfSendFile], existingCount: Int) {
        for file in files {
            if let rejection = AttachmentIntake.rejection(
                name: file.name, path: file.url.path, isRegularFile: file.isRegularFile,
                isImage: file.type?.conforms(to: .image) == true, byteCount: file.byteCount) {
                refuse(file, .reply(rejection))
            } else if existingCount >= AttachmentIntake.maxAttachments {
                refuse(file, .reply(.tooMany(limit: AttachmentIntake.maxAttachments)))
            } else {
                going.append(file.url)
            }
        }
    }

    private mutating func refuse(_ file: ShelfSendFile, _ reason: Reason) {
        refused.append(Refusal(url: file.url, reason: reason))
    }
}

/// The line shown where files were added: how many went in, then why the others didn't.
public enum AttachNotice {
    /// More reasons than this would push the field off a small panel.
    static let shownReasons = 2

    /// Nil when there is nothing to explain. `reasons` has one per refused file; files refused
    /// for the same reason share a sentence, and the reason most files share comes first.
    public static func text(attached: Int, reasons: [String], note: String? = nil) -> String? {
        guard !reasons.isEmpty || note != nil else { return nil }
        let counts = Dictionary(reasons.map { ($0, 1) }, uniquingKeysWith: +)
        var distinct: [String] = []
        for reason in reasons where !distinct.contains(reason) { distinct.append(reason) }
        // `sorted` keeps the order of equal elements.
        let shown = distinct.sorted { counts[$0, default: 0] > counts[$1, default: 0] }
            .prefix(shownReasons)
        let unexplained = reasons.count { !shown.contains($0) }
        var parts = attached > 0 ? ["\(attached) attached."] : []
        parts += shown
        if unexplained > 0 {
            parts.append(
                "\(unexplained) more \(unexplained == 1 ? "file was" : "files were") refused too.")
        }
        if let note { parts.append(note) }
        return parts.joined(separator: " ")
    }
}
