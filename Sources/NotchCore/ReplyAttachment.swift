import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An image format Claude Code's Read tool opens as a picture.
public enum ImageFormat: String, Sendable, Equatable, CaseIterable {
    case png, jpeg, gif, webp

    public var fileExtension: String { self == .jpeg ? "jpg" : rawValue }

    /// From the leading bytes, so a renamed or mislabeled file is not trusted by its name.
    public static func sniff(_ data: Data) -> ImageFormat? {
        let bytes = [UInt8](data.prefix(12))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return .png }
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return .jpeg }
        if bytes.starts(with: Array("GIF87a".utf8)) || bytes.starts(with: Array("GIF89a".utf8)) {
            return .gif
        }
        if bytes.count == 12, bytes.starts(with: Array("RIFF".utf8)),
           Array(bytes[8..<12]) == Array("WEBP".utf8) {
            return .webp
        }
        return nil
    }
}

/// One image or file waiting in a reply draft, before it is sent.
public struct ReplyAttachment: Identifiable, Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        /// Pasted or dropped image bytes in a format Claude reads.
        case imageData(Data, ImageFormat)
        /// Any file that is not an image Claude reads; sent by its own path, never copied.
        case file(URL)
    }

    public let id: UUID
    public let content: Content
    public let name: String

    public init(id: UUID = UUID(), content: Content, name: String) {
        self.id = id
        self.content = content
        self.name = name
    }

    public var isImage: Bool {
        if case .imageData = content { return true }
        return false
    }
}

extension [ReplyAttachment] {
    /// Points files waiting in a draft at where they are now.
    public mutating func relocate(_ moves: [ShelfMove]) {
        let targets = Shelf.targets(moves)
        self = map { attachment in
            guard case .file(let url) = attachment.content, let target = targets[Shelf.key(url)]
            else { return attachment }
            return ReplyAttachment(
                id: attachment.id, content: .file(target), name: target.lastPathComponent)
        }
    }
}

/// What the message names once the attachment is on disk where Claude can read it.
public struct SentAttachment: Equatable, Sendable {
    public enum Kind: Sendable, Equatable { case image, file }

    public let kind: Kind
    public let path: String

    public init(kind: Kind, path: String) {
        self.kind = kind
        self.path = path
    }
}

public enum AttachmentRejection: Error, Equatable, Sendable {
    case tooMany(limit: Int)
    case imageTooLarge(name: String, bytes: Int)
    case notAnImage
    case notAFile(name: String)
    case unreadable(name: String)
    /// The message names one path per line, so a path holding a line break cannot be sent.
    case lineBreakInPath(name: String)
}

extension AttachmentRejection: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case let .tooMany(limit):
            "A message holds at most \(limit) attachments."
        case let .imageTooLarge(name, bytes):
            "\(name) is \(Self.size(bytes)); images can be at most "
                + "\(Self.size(AttachmentIntake.maxImageBytes))."
        case .notAnImage:
            "The pasted data is not an image."
        case let .notAFile(name):
            "\(name) is a folder or not a regular file."
        case let .unreadable(name):
            "Could not read \(name)."
        case let .lineBreakInPath(name):
            "The path of \(name) has a line break, so it cannot go in a message."
        }
    }

    private static func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

/// Turns pasteboard and drop contents into attachments, with the type and size limits.
public enum AttachmentIntake {
    public static let maxAttachments = 6
    /// Claude Code downsizes large images itself; this only stops a stray huge paste.
    public static let maxImageBytes = 10 * 1024 * 1024

    public enum PasteAction: Equatable, Sendable {
        case attach
        /// Leave Command-V to the text field.
        case pasteText
    }

    /// Files win over their text (Finder also puts the file name on the pasteboard); an image
    /// only wins when there is no text, so copying rich text still pastes the words.
    public static func pasteAction(
        hasFileURLs: Bool, hasImage: Bool, hasText: Bool
    ) -> PasteAction {
        if hasFileURLs { return .attach }
        return hasImage && !hasText ? .attach : .pasteText
    }

    /// Image bytes from a paste or a dragged picture. Formats Claude cannot read (the TIFF a
    /// screenshot puts on the pasteboard, HEIC) are converted to PNG.
    public static func attachment(
        forImageData data: Data, name: String = "Pasted image"
    ) -> Result<ReplyAttachment, AttachmentRejection> {
        let image: (Data, ImageFormat)
        if let format = ImageFormat.sniff(data) {
            image = (data, format)
        } else if let png = convertedToPNG(data) {
            image = (png, .png)
        } else {
            return .failure(.notAnImage)
        }
        guard image.0.count <= maxImageBytes else {
            return .failure(.imageTooLarge(name: name, bytes: image.0.count))
        }
        return .success(ReplyAttachment(content: .imageData(image.0, image.1), name: name))
    }

    /// Why a reply can't take a file, as far as can be told without opening it.
    static func rejection(
        name: String, path: String, isRegularFile: Bool, isImage: Bool, byteCount: Int
    ) -> AttachmentRejection? {
        if path.contains(where: \.isNewline) { return .lineBreakInPath(name: name) }
        guard isRegularFile else { return .notAFile(name: name) }
        guard isImage, byteCount > maxImageBytes else { return nil }
        return .imageTooLarge(name: name, bytes: byteCount)
    }

    /// A dropped or copied file URL: an image is read now (so a later edit cannot change what
    /// is sent); anything else is sent by path. Folders are refused.
    public static func attachment(
        forFile url: URL
    ) -> Result<ReplyAttachment, AttachmentRejection> {
        let name = url.lastPathComponent
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard let values else { return .failure(.unreadable(name: name)) }
        // Checked before reading, so a huge file is never loaded.
        if let rejection = rejection(
            name: name, path: url.path, isRegularFile: values.isRegularFile == true,
            isImage: isImageFile(url), byteCount: values.fileSize ?? 0) {
            return .failure(rejection)
        }
        guard isImageFile(url) else {
            return .success(ReplyAttachment(content: .file(url.standardizedFileURL), name: name))
        }
        guard let data = try? Data(contentsOf: url) else {
            return .failure(.unreadable(name: name))
        }
        let image = attachment(forImageData: data, name: name)
        // An SVG counts as an image but can't be converted; the session can still open the file.
        if case .failure(.notAnImage) = image {
            return .success(ReplyAttachment(content: .file(url.standardizedFileURL), name: name))
        }
        return image
    }

    /// One result per file. Once `room` files are in, the rest are refused without being read.
    public static func attachments(
        forFiles urls: [URL], room: Int
    ) -> [Result<ReplyAttachment, AttachmentRejection>] {
        var left = room
        return urls.map { url in
            guard left > 0 else { return .failure(.tooMany(limit: maxAttachments)) }
            let result = attachment(forFile: url)
            if case .success = result { left -= 1 }
            return result
        }
    }

    /// Adds `incoming` to `existing` up to `maxAttachments`; returns the new list and every
    /// rejection, in order, for the field to show.
    public static func merge(
        _ incoming: [Result<ReplyAttachment, AttachmentRejection>],
        into existing: [ReplyAttachment]
    ) -> (attachments: [ReplyAttachment], rejections: [AttachmentRejection]) {
        var attachments = existing
        var rejections: [AttachmentRejection] = []
        for result in incoming {
            switch result {
            case let .success(attachment):
                if attachments.count < maxAttachments {
                    attachments.append(attachment)
                } else if !rejections.contains(.tooMany(limit: maxAttachments)) {
                    rejections.append(.tooMany(limit: maxAttachments))
                }
            case let .failure(rejection):
                rejections.append(rejection)
            }
        }
        return (attachments, rejections)
    }

    private static func isImageFile(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    }

    private static func convertedToPNG(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

/// The app's private copy of images sent in replies: `<root>/<session>/<uuid>.<ext>`, folders
/// 0700 and files 0600. Claude reads them by absolute path, so they stay until the session ends.
public struct ReplyAttachmentStore: Sendable {
    public let root: URL

    public init(root: URL = NotchPaths.attachmentsURL) {
        self.root = root
    }

    /// Writes the images and returns what the message should name, in the same order.
    public func save(
        _ attachments: [ReplyAttachment], sessionId: String
    ) throws -> [SentAttachment] {
        var sent: [SentAttachment] = []
        for attachment in attachments {
            switch attachment.content {
            case let .imageData(data, format):
                let folder = try folder(for: sessionId)
                let name = "\(UUID().uuidString).\(format.fileExtension)"
                let file = folder.appendingPathComponent(name)
                try data.write(to: file, options: .withoutOverwriting)
                try FileManager.default.setAttributes(
                    [.posixPermissions: 0o600], ofItemAtPath: file.path)
                sent.append(SentAttachment(kind: .image, path: file.path))
            case let .file(url):
                sent.append(SentAttachment(kind: .file, path: url.path))
            }
        }
        return sent
    }

    /// Called once the session ended: nothing can read its images any more.
    public func removeFiles(sessionId: String) {
        try? FileManager.default.removeItem(at: folderURL(for: sessionId))
    }

    /// Clears folders whose newest entry is older than `cutoff`: copies left by sessions that
    /// ended while the app was not running. Recent ones stay, since an idle session can resume.
    public func removeStale(olderThan cutoff: Date) {
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let folders = try? manager.contentsOfDirectory(
            at: root, includingPropertiesForKeys: keys)
        else { return }
        for folder in folders {
            let entries = (try? manager.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: keys)) ?? []
            let newest = ([folder] + entries)
                .compactMap { try? $0.resourceValues(forKeys: Set(keys)).contentModificationDate }
                .max()
            if let newest, newest < cutoff { try? manager.removeItem(at: folder) }
        }
    }

    func folderURL(for sessionId: String) -> URL {
        // Percent-encoding keeps distinct ids distinct and leaves no "/" or "..".
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_")
        let name = sessionId.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return root.appendingPathComponent(name.isEmpty ? "_" : name, isDirectory: true)
    }

    private func folder(for sessionId: String) throws -> URL {
        let manager = FileManager.default
        let folder = folderURL(for: sessionId)
        for directory in [root, folder] {
            try manager.createDirectory(
                at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            // createDirectory applies the mode only to directories it creates.
            try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        }
        return folder
    }
}

/// The text sent to the session: what shiba typed, then one line per attachment. Paths are
/// not quoted: Claude reads a line-final path with spaces as one path.
public enum ReplyMessage {
    public static func compose(text: String, attachments: [SentAttachment]) -> String {
        var lines: [String] = []
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { lines.append(typed) }
        for attachment in attachments {
            let label = attachment.kind == .image ? "Image" : "File"
            lines.append("\(label): \(attachment.path)")
        }
        return lines.joined(separator: "\n")
    }
}
