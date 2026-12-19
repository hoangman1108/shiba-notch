import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// A file sent with a chat message. The file is copied into the attachment folder when it is
/// attached, so the chat keeps working after the original moves, and is named by its id, so its
/// path never holds a comma (Codex splits `--image=` values on commas).
public struct ChatAttachment: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case image
        case pdf
        case text
    }

    public let id: UUID
    public let kind: Kind
    /// The original file name, shown on the chip and given to the model as the title.
    public let name: String
    public let storedName: String
    public let byteCount: Int

    public init(id: UUID = UUID(), kind: Kind, name: String, storedName: String, byteCount: Int) {
        self.id = id
        self.kind = kind
        self.name = name
        self.storedName = storedName
        self.byteCount = byteCount
    }
}

public enum ChatAttachmentError: Error, Equatable, Sendable {
    case unreadable(String)
    case unsupported(String)
    case empty(String)
    case tooLarge(String, limit: Int)
    case messageTooLarge(limit: Int)
    /// This file does not fit beside those already in the message.
    case overMessageLimit(String, limit: Int)
    case pdfHasNoText(String)

    public var message: String {
        switch self {
        case .unreadable(let name): "Couldn't read \(name)."
        case .unsupported(let name):
            "\(name) isn't an image, PDF or text file, so Chat can't take it."
        case .empty(let name): "\(name) is empty."
        case .tooLarge(let name, let limit):
            "\(name) is over the "
                + ByteCountFormatter.string(fromByteCount: Int64(limit), countStyle: .file)
                + " limit for this kind of file."
        case .messageTooLarge(let limit):
            "The files in this message are over "
                + ByteCountFormatter.string(fromByteCount: Int64(limit), countStyle: .file)
                + " together. Remove some, or send them in a later message."
        case .overMessageLimit(let name, let limit):
            "\(name) would take this message over "
                + ByteCountFormatter.string(fromByteCount: Int64(limit), countStyle: .memory)
                + "."
        case .pdfHasNoText(let name):
            "Codex can only read a PDF's text, and \(name) has none (it may be scanned). "
                + "Send it to Claude instead."
        }
    }
}

/// The attachment folder: every attached file, named `<id>.<ext>`.
public struct ChatAttachmentStore: Sendable {
    public let directory: URL

    /// Both CLIs drop a file that is too big without any error, so the limits are checked here.
    /// A PDF over about 15 MB was dropped by Claude in the spike (docs/spike-chat.md).
    public static let imageLimit = 10 * 1024 * 1024
    public static let pdfLimit = 15 * 1024 * 1024
    public static let textLimit = 256 * 1024
    /// One stdin line carries every file of a message as base64; the spike sent 16 MB lines.
    public static let messageLimit = 20 * 1024 * 1024
    static let largestLimit = max(imageLimit, pdfLimit, textLimit)

    /// Formats both CLIs take as they are; anything else decodable is converted to PNG first.
    private static let passThroughImages: Set<String> = [
        UTType.png.identifier, UTType.jpeg.identifier, UTType.gif.identifier,
        UTType.webP.identifier,
    ]

    public init(directory: URL) {
        self.directory = directory
    }

    /// Only the last path component: a name read back from a chat file never leaves the folder.
    public func url(for attachment: ChatAttachment) -> URL {
        directory.appendingPathComponent((attachment.storedName as NSString).lastPathComponent)
    }

    /// Checks the file's bytes, then copies it in. Images that neither CLI accepts as they are
    /// (HEIC, TIFF, BMP) are converted to PNG.
    public func importFile(_ source: URL) throws -> ChatAttachment {
        let name = source.lastPathComponent
        // Checked before reading, so a huge file is never loaded only to be refused.
        let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= Self.largestLimit else {
            throw ChatAttachmentError.tooLarge(name, limit: Self.largestLimit)
        }
        guard let data = try? Data(contentsOf: source) else {
            throw ChatAttachmentError.unreadable(name)
        }
        guard !data.isEmpty else { throw ChatAttachmentError.empty(name) }
        let id = UUID()
        let (kind, ext, bytes) = try Self.classify(data, name: name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let storedName = "\(id.uuidString).\(ext)"
        try bytes.write(to: directory.appendingPathComponent(storedName), options: .atomic)
        return ChatAttachment(
            id: id, kind: kind, name: name, storedName: storedName, byteCount: bytes.count)
    }

    /// Why these files can't go in one message to `agent`, checked before a chat is created or a
    /// message queued, so a mistake leaves the draft in the field instead of a failed answer.
    public func problem(with attachments: [ChatAttachment], agent: ChatAgent)
        -> ChatAttachmentError?
    {
        if attachments.reduce(0, { $0 + $1.byteCount }) > Self.messageLimit {
            return .messageTooLarge(limit: Self.messageLimit)
        }
        guard agent == .codex else { return nil }
        for attachment in attachments where attachment.kind == .pdf {
            let text = Self.pdfText(at: url(for: attachment))
            if text.isEmpty { return .pdfHasNoText(attachment.name) }
            // Codex gets the text inlined in the prompt, so it counts like a text file.
            if text.utf8.count > Self.textLimit {
                return .tooLarge(attachment.name, limit: Self.textLimit)
            }
        }
        return nil
    }

    static func pdfText(at url: URL) -> String {
        (PDFDocument(url: url)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func discard(_ attachments: [ChatAttachment]) {
        for attachment in attachments {
            try? FileManager.default.removeItem(at: url(for: attachment))
        }
    }

    /// Removes files no chat refers to. Unsent drafts live only in memory, so at launch any
    /// such file belongs to a draft that is gone.
    public func prune(keeping kept: Set<String>) {
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where !kept.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func classify(
        _ data: Data, name: String
    ) throws -> (ChatAttachment.Kind, String, Data) {
        if let image = try imageBytes(data, name: name) { return image }
        if data.starts(with: Data("%PDF".utf8)) {
            guard data.count <= pdfLimit else {
                throw ChatAttachmentError.tooLarge(name, limit: pdfLimit)
            }
            guard PDFDocument(data: data) != nil else { throw ChatAttachmentError.unreadable(name) }
            return (.pdf, "pdf", data)
        }
        // NUL bytes are valid UTF-8, so they alone mark a binary file that happens to decode.
        guard !data.contains(0) else { throw ChatAttachmentError.unsupported(name) }
        guard data.count <= textLimit else {
            throw ChatAttachmentError.tooLarge(name, limit: textLimit)
        }
        guard String(data: data, encoding: .utf8) != nil else {
            throw ChatAttachmentError.unsupported(name)
        }
        return (.text, "txt", data)
    }

    private static func imageBytes(
        _ data: Data, name: String
    ) throws -> (ChatAttachment.Kind, String, Data)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let type = CGImageSourceGetType(source) as String?,
            let utType = UTType(type), utType.conforms(to: .image),
            CGImageSourceGetCount(source) > 0,
            CGImageSourceCreateImageAtIndex(source, 0, nil) != nil
        else { return nil }
        guard data.count <= imageLimit else {
            throw ChatAttachmentError.tooLarge(name, limit: imageLimit)
        }
        if passThroughImages.contains(type) {
            return (.image, utType.preferredFilenameExtension ?? "png", data)
        }
        let png = try uprightPNG(from: source, name: name)
        // A converted photo can be several times its HEIC size.
        guard png.count <= imageLimit else {
            throw ChatAttachmentError.tooLarge(name, limit: imageLimit)
        }
        return (.image, "png", png)
    }

    /// An image attachment's size as shown (EXIF orientation applied), read from the file's
    /// header without decoding it; nil for other kinds, or when the file is gone.
    public func pixelSize(of attachment: ChatAttachment) -> CGSize? {
        guard attachment.kind == .image,
            let source = CGImageSourceCreateWithURL(url(for: attachment) as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0
        else { return nil }
        // Orientations 5 to 8 turn the picture a quarter, so its sides swap.
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        return orientation >= 5 ? CGSize(width: height, height: width)
            : CGSize(width: width, height: height)
    }

    /// The most pixels a preview decodes on its longest side, so a long panorama can't make a
    /// huge thumbnail.
    static let thumbnailPixelCap = 1024

    /// An upright copy of an image attachment big enough to fill `frame` (in pixels) once
    /// cropped, so the short side is never stretched; nil for other kinds, or when the file is
    /// gone. Reads the file, so call it off the main actor.
    public func thumbnail(for attachment: ChatAttachment, filling frame: CGSize) -> CGImage? {
        guard let size = pixelSize(of: attachment),
            let source = CGImageSourceCreateWithURL(url(for: attachment) as CFURL, nil)
        else { return nil }
        let scale = max(frame.width / size.width, frame.height / size.height)
        let longest = (scale * max(size.width, size.height)).rounded(.up)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(Int(longest), 1), Self.thumbnailPixelCap),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Full size, with the EXIF orientation baked in: PNG keeps no orientation, so a portrait
    /// phone photo would otherwise reach the model sideways.
    private static func uprightPNG(from source: CGImageSource, name: String) throws -> Data {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height, 1),
        ]
        let png = NSMutableData()
        guard
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            let destination = CGImageDestinationCreateWithData(
                png, UTType.png.identifier as CFString, 1, nil)
        else { throw ChatAttachmentError.unreadable(name) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ChatAttachmentError.unreadable(name)
        }
        return png as Data
    }
}

/// What one message sends to the CLI: Claude's stream-json stdin line, or Codex's prompt and
/// image paths. Built off the main actor, since a PDF can be 20 MB of base64.
public enum ChatPayload {
    /// Neither CLI is proven to take an empty prompt next to a file, so a file-only message
    /// says this instead.
    static func promptText(_ text: String, attachmentCount: Int) -> String {
        guard text.isEmpty else { return text }
        return attachmentCount == 1 ? "Here is the attached file." : "Here are the attached files."
    }

    /// One user message for `--input-format stream-json`, as a single line ending in "\n".
    public static func claudeLine(
        text: String, attachments: [ChatAttachment], store: ChatAttachmentStore
    ) throws -> Data {
        var content: [[String: Any]] = []
        for attachment in attachments {
            content.append(try claudeBlock(attachment, store: store))
        }
        let prompt = promptText(text, attachmentCount: attachments.count)
        let message: [String: Any] = [
            "role": "user",
            "content": content.isEmpty
                ? prompt as Any : content + [["type": "text", "text": prompt]],
        ]
        // Not pretty-printed: the CLI reads one JSON value per line.
        var line = try JSONSerialization.data(
            withJSONObject: ["type": "user", "message": message], options: [.withoutEscapingSlashes]
        )
        line.append(0x0A)
        return line
    }

    private static func claudeBlock(
        _ attachment: ChatAttachment, store: ChatAttachmentStore
    ) throws -> [String: Any] {
        let data = try read(attachment, store: store)
        switch attachment.kind {
        case .image:
            let type = UTType(filenameExtension: (attachment.storedName as NSString).pathExtension)
            return [
                "type": "image",
                "source": [
                    "type": "base64", "media_type": type?.preferredMIMEType ?? "image/png",
                    "data": data.base64EncodedString(),
                ],
            ]
        case .pdf:
            return [
                "type": "document", "title": attachment.name,
                "source": [
                    "type": "base64", "media_type": "application/pdf",
                    "data": data.base64EncodedString(),
                ],
            ]
        case .text:
            // The API takes a text source only as text/plain, whatever the file's language.
            return [
                "type": "document", "title": attachment.name,
                "source": [
                    "type": "text", "media_type": "text/plain",
                    "data": String(decoding: data, as: UTF8.self),
                ],
            ]
        }
    }

    /// Codex takes images by path and nothing else, so text files and a PDF's text go into the
    /// prompt, each wrapped in a tag naming the file.
    public static func codexInput(
        text: String, attachments: [ChatAttachment], store: ChatAttachmentStore
    ) throws -> (prompt: String, images: [URL]) {
        var files: [String] = []
        var images: [URL] = []
        for attachment in attachments {
            switch attachment.kind {
            case .image:
                images.append(store.url(for: attachment))
            case .text:
                let body = String(decoding: try read(attachment, store: store), as: UTF8.self)
                files.append(wrapped(body, name: attachment.name))
            case .pdf:
                let body = ChatAttachmentStore.pdfText(at: store.url(for: attachment))
                guard !body.isEmpty else {
                    throw ChatAttachmentError.pdfHasNoText(attachment.name)
                }
                files.append(wrapped(body, name: attachment.name))
            }
        }
        let prompt = promptText(text, attachmentCount: attachments.count)
        return ((files + [prompt]).joined(separator: "\n\n"), images)
    }

    private static func wrapped(_ body: String, name: String) -> String {
        let quoted = name.replacingOccurrences(of: "\"", with: "'")
        return "<file name=\"\(quoted)\">\n\(body)\n</file>"
    }

    private static func read(_ attachment: ChatAttachment, store: ChatAttachmentStore) throws
        -> Data
    {
        guard let data = try? Data(contentsOf: store.url(for: attachment)) else {
            throw ChatAttachmentError.unreadable(attachment.name)
        }
        return data
    }
}
