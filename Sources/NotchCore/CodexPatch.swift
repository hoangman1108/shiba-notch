import Foundation

/// The files a Codex `apply_patch` call touches. Codex sends the whole patch as
/// `tool_input.command`; the notch shows only the names from its file headers.
enum CodexPatch {
    static let toolName = "apply_patch"
    private static let headers = ["*** Add File: ", "*** Update File: ", "*** Delete File: "]

    static func files(in input: JSONValue?) -> [String] {
        guard let patch = input?["command"]?.stringValue else { return [] }
        var files: [String] = []
        for line in patch.split(whereSeparator: \.isNewline) {
            guard let header = headers.first(where: { line.hasPrefix($0) }) else { continue }
            let path = line.dropFirst(header.count).trimmingCharacters(in: .whitespaces)
            if !path.isEmpty, !files.contains(path) { files.append(path) }
        }
        return files
    }

    /// "Navigation.swift", or "Navigation.swift and 2 more"; nil when no header names a file.
    static func summary(of input: JSONValue?) -> String? {
        let names = files(in: input).map { URL(fileURLWithPath: $0).lastPathComponent }
        guard let first = names.first else { return nil }
        return names.count == 1 ? first : "\(first) and \(names.count - 1) more"
    }
}
