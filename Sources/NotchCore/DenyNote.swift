import Foundation

/// Short text shiba types into a hook answer: a deny note or a question's typed answer.
public enum TypedNote {
    public static let maxCharacters = 2_000

    /// nil for text that is only whitespace, so the caller falls back to the plain answer.
    public static func trimmed(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxCharacters))
    }
}

/// The text a deny sends back to Claude. Claude Code hands `decision.message` to the model as
/// the tool result, so a note tells the agent why and what to do instead.
/// Contract: https://code.claude.com/docs/en/hooks#permissionrequest-decision-control
public enum DenyNote {
    static let plainMessage = "Denied from ShibaNotch"

    public static func message(for note: String) -> String {
        guard let text = TypedNote.trimmed(note) else { return plainMessage }
        return "\(plainMessage): \(text)"
    }

    /// Encoded, not concatenated: the note is typed text and may hold quotes or newlines.
    public static func hookResponse(note: String) -> Data {
        let output: JSONValue = .object([
            "hookSpecificOutput": .object([
                "hookEventName": .string("PermissionRequest"),
                "decision": .object([
                    "behavior": .string("deny"),
                    "message": .string(message(for: note)),
                ]),
            ])
        ])
        return JSONValue.sortedData(output)
    }
}
