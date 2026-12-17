import Foundation

/// How the Changes view's Open button opens a changed file.
///
/// Handing the file to its default app would run it: a `.command`, `.terminal`, `.workflow`,
/// `.app`, `.pkg` or extensionless executable is launched rather than shown. A list of
/// dangerous types can never be complete, so every file goes to a text editor instead, which
/// only ever shows it.
public enum ChangedFileOpener {
    public static let fallbackEditor = "com.apple.TextEdit"

    /// Apps that act on a file instead of showing it. A plain-text default set to one of these
    /// would run the file again, so TextEdit is used then.
    static let runners: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty",
        "com.apple.ScriptEditor2", "com.apple.Automator", "com.apple.installer",
        "com.apple.archiveutility",
    ]

    public enum Availability: Equatable, Sendable {
        case available
        case unavailable(reason: String)
    }

    /// A deleted file has nothing on disk, and a binary one shows as noise in a text editor;
    /// Reveal in Finder covers that case.
    public static func availability(of file: TurnFileChange, existsOnDisk: Bool) -> Availability {
        guard file.status != .deleted, existsOnDisk else {
            return .unavailable(reason: "The file is no longer on disk")
        }
        guard !file.isBinary else {
            return .unavailable(reason: "Binary file: use Reveal in Finder")
        }
        return .available
    }

    /// The bundle id of the editor to open with: the user's default app for plain text,
    /// unless there is none or it is one that runs files.
    public static func editorBundleID(plainTextDefault: String?) -> String {
        guard let plainTextDefault, !runners.contains(plainTextDefault) else {
            return fallbackEditor
        }
        return plainTextDefault
    }
}
