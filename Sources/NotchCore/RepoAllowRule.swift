import Foundation

/// Claude Code's own "don't ask again" suggestion for this repo, from a PermissionRequest's
/// `permission_suggestions`. Answering with it makes Claude Code save the rule to the repo's
/// `.claude/settings.local.json` itself; the notch never writes settings files.
public struct RepoAllowRule: Codable, Sendable, Equatable {
    /// Echoed back unchanged as the reply's `updatedPermissions`.
    public let updates: [JSONValue]
    /// Rules in settings syntax, such as `Bash(npm run dev)`, for the menu label.
    public let rules: [String]

    static let repoDestination = "localSettings"

    /// Only allow rules saved to this repo count: session-only, user-wide and mode changes
    /// are not what "Always allow in this repo" promises.
    public static func from(suggestions: JSONValue?) -> RepoAllowRule? {
        guard case .array(let entries)? = suggestions else { return nil }
        var updates: [JSONValue] = []
        var rules: [String] = []
        for entry in entries {
            guard entry["type"]?.stringValue == "addRules",
                entry["behavior"]?.stringValue == "allow",
                entry["destination"]?.stringValue == repoDestination,
                let labels = ruleLabels(entry["rules"])
            else { continue }
            updates.append(entry)
            rules += labels
        }
        return updates.isEmpty ? nil : RepoAllowRule(updates: updates, rules: rules)
    }

    private static func ruleLabels(_ value: JSONValue?) -> [String]? {
        guard case .array(let rules)? = value, !rules.isEmpty else { return nil }
        var labels: [String] = []
        for rule in rules {
            guard let tool = rule["toolName"]?.stringValue, !tool.isEmpty else { return nil }
            let content = rule["ruleContent"]?.stringValue ?? ""
            labels.append(content.isEmpty ? tool : "\(tool)(\(content))")
        }
        return labels
    }
}
