import Foundation

/// Reads what is copied, for a shelf made from the clipboard.
public enum ShelfClipboard {
    public enum Content: Equatable, Sendable {
        case files([URL])
        case text(String)
        /// PNG data.
        case image(Data)
        /// Marked as secret by the app it was copied from, usually a password manager.
        case concealed
        case nothing
    }

    /// What a password manager puts on the pasteboard beside a password (nspasteboard.org).
    public static let concealedType = "org.nspasteboard.ConcealedType"

    /// Files win over the names Finder copies with them, and text over the picture that
    /// spreadsheets and slides copy with it, as when pasting into a chat.
    public static func content(
        types: Set<String>, files: [URL], text: String?, image: () -> Data?
    ) -> Content {
        if types.contains(concealedType) { return .concealed }
        if !files.isEmpty { return .files(files) }
        if let text, !text.isEmpty { return .text(text) }
        return image().map(Content.image) ?? .nothing
    }
}
