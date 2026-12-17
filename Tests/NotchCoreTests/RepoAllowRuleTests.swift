import Foundation
import Testing

@testable import NotchCore

@Suite struct RepoAllowRuleTests {
    func entry(
        type: String = "addRules", behavior: String = "allow",
        destination: String = "localSettings", rules: [[String: String]]
    ) -> JSONValue {
        .object([
            "type": .string(type), "behavior": .string(behavior),
            "destination": .string(destination),
            "rules": .array(rules.map { .object($0.mapValues(JSONValue.string)) }),
        ])
    }

    @Test func picksTheRepoAllowRuleAndLabelsIt() throws {
        let local = entry(rules: [["toolName": "Bash", "ruleContent": "npm run dev"]])
        let rule = try #require(RepoAllowRule.from(suggestions: .array([local])))
        #expect(rule.updates == [local])
        #expect(rule.rules == ["Bash(npm run dev)"])
    }

    @Test func aRuleWithoutContentNamesTheWholeTool() {
        let local = entry(rules: [["toolName": "mcp__github__get_issue"]])
        #expect(RepoAllowRule.from(suggestions: .array([local]))?.rules
            == ["mcp__github__get_issue"])
    }

    @Test func ignoresSuggestionsThatAreNotRepoAllowRules() {
        let others: [JSONValue] = [
            entry(destination: "session", rules: [["toolName": "Bash"]]),
            entry(destination: "userSettings", rules: [["toolName": "Bash"]]),
            entry(behavior: "deny", rules: [["toolName": "Bash"]]),
            entry(type: "setMode", rules: [["toolName": "Bash"]]),
            entry(rules: []),
            entry(rules: [["ruleContent": "ls"]]),
        ]
        #expect(RepoAllowRule.from(suggestions: .array(others)) == nil)
        #expect(RepoAllowRule.from(suggestions: nil) == nil)
        #expect(RepoAllowRule.from(suggestions: .string("x")) == nil)
    }

    @Test func allowInRepoEchoesTheRuleAsUpdatedPermissions() throws {
        let local = entry(rules: [["toolName": "Bash", "ruleContent": "npm test"]])
        let rule = try #require(RepoAllowRule.from(suggestions: .array([local])))
        let data = HookServer.hookResponse(for: .allowInRepo, repoRule: rule)
        let output = try JSONDecoder().decode(JSONValue.self, from: data)
        let decision = output["hookSpecificOutput"]?["decision"]
        #expect(output["hookSpecificOutput"]?["hookEventName"] == .string("PermissionRequest"))
        #expect(decision?["behavior"] == .string("allow"))
        #expect(decision?["updatedPermissions"] == .array([local]))
    }

    @Test func allowInRepoWithoutARuleIsAPlainAllow() {
        #expect(HookServer.hookResponse(for: .allowInRepo) == HookServer.hookResponse(for: .allow))
    }

    @Test func hookEventDecodesPermissionSuggestions() throws {
        let json = #"""
            {"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/p",
            "tool_name":"Bash","tool_input":{"command":"ls"},
            "permission_suggestions":[{"type":"addRules","behavior":"allow",
            "destination":"localSettings","rules":[{"toolName":"Bash","ruleContent":"ls"}]}]}
            """#
        let event = try HookEvent.decode(Data(json.utf8))
        #expect(RepoAllowRule.from(suggestions: event.permissionSuggestions)?.rules
            == ["Bash(ls)"])
    }
}
