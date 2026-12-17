import Foundation

/// An AskUserQuestion call the notch can answer with one chip: a single question, single choice.
/// Contract: https://code.claude.com/docs/en/hooks#tools-that-require-user-interaction
public struct AskedQuestion: Codable, Sendable, Equatable {
    public let question: String
    public let header: String?
    public let options: [String]

    public init(question: String, header: String? = nil, options: [String]) {
        self.question = question
        self.header = header
        self.options = options
    }

    /// nil unless the input holds exactly one question, not multi-select, whose options all have
    /// distinct non-empty labels. Every other shape is left to Claude's own question prompt.
    public static func chipEligible(from toolInput: JSONValue?) -> AskedQuestion? {
        guard case .array(let questions)? = toolInput?["questions"], questions.count == 1,
            let entry = questions.first,
            let question = ApprovalFormatter.nonEmptyString(entry["question"]),
            entry["multiSelect"] != .bool(true),
            case .array(let rawOptions)? = entry["options"], !rawOptions.isEmpty
        else { return nil }
        // Labels stay exactly as sent: the answer must match one byte for byte.
        let labels = rawOptions.compactMap { option -> String? in
            guard ApprovalFormatter.nonEmptyString(option["label"]) != nil else { return nil }
            return option["label"]?.stringValue
        }
        guard labels.count == rawOptions.count, Set(labels).count == labels.count else {
            return nil
        }
        return AskedQuestion(
            question: question,
            header: ApprovalFormatter.nonEmptyString(entry["header"]),
            options: labels
        )
    }

    /// The PreToolUse stdout that answers the question: the tool input echoed back unchanged
    /// with `answers` added. nil when `answer` is not one of the question's own option labels.
    public static func hookResponse(answer: String, toolInput: JSONValue) -> Data? {
        guard let asked = chipEligible(from: toolInput), asked.options.contains(answer) else {
            return nil
        }
        return answered(answer, toolInput: toolInput)
    }

    /// Like `hookResponse(answer:toolInput:)` for text shiba typed under "Something else…":
    /// Claude Code takes any string as the answer, as it does for its own "Other" option.
    /// nil for blank text or a question the notch could not show as chips.
    public static func hookResponse(typedAnswer: String, toolInput: JSONValue) -> Data? {
        guard chipEligible(from: toolInput) != nil, let text = TypedNote.trimmed(typedAnswer) else {
            return nil
        }
        return answered(text, toolInput: toolInput)
    }

    private static func answered(_ answer: String, toolInput: JSONValue) -> Data? {
        guard case .object(var input) = toolInput,
            case .array(let questions)? = input["questions"],
            let rawQuestion = questions.first?["question"]?.stringValue
        else { return nil }
        input["answers"] = .object([rawQuestion: .string(answer)])
        let output: JSONValue = .object([
            "hookSpecificOutput": .object([
                "hookEventName": .string("PreToolUse"),
                "permissionDecision": .string("allow"),
                "updatedInput": .object(input),
            ])
        ])
        return JSONValue.sortedData(output)
    }
}
