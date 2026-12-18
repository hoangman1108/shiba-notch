import Foundation
import Testing

@testable import NotchCore

@Suite struct ApprovalFormatterTests {
    func summary(_ tool: String, _ fields: [String: JSONValue]) -> String {
        ApprovalFormatter.summary(toolName: tool, toolInput: .object(fields))
    }

    @Test func bashShowsCommand() {
        #expect(summary("Bash", ["command": .string("git status")]) == "git status")
    }

    @Test func bashKeepsEveryLineAndCollapsesWhitespace() {
        let command = "\n  npm   run\tbuild \\\n  --prod\n\nrm -rf dist"
        let expected = "npm run build \\\n--prod\nrm -rf dist"
        #expect(summary("Bash", ["command": .string(command)]) == expected)
    }

    @Test func bashTruncatesAtTheCommandLimit() {
        let long = String(repeating: "é", count: 3000)
        let result = summary("Bash", ["command": .string(long)])
        #expect(result.count == ApprovalFormatter.commandLimit)
        #expect(result.hasSuffix("…"))
    }

    @Test func bashLongerThanAOneLineSummaryIsUnchanged() {
        let command = String(repeating: "b", count: 300)
        #expect(summary("Bash", ["command": .string(command)]) == command)
    }

    @Test(arguments: [
        JSONValue.number(42), .null, .string(""), .string("  \n "), .array([.string("ls")]),
    ])
    func bashWithUnusableCommandFallsBackToToolName(command: JSONValue) {
        #expect(summary("Bash", ["command": command]) == "Bash")
    }

    @Test(arguments: [
        ("Edit", "Edit Models.swift"),
        ("MultiEdit", "Edit Models.swift"),
        ("Write", "Write Models.swift"),
    ])
    func fileToolsShowBasename(tool: String, expected: String) {
        let input: [String: JSONValue] = ["file_path": .string("/repo/Sources/Models.swift")]
        #expect(summary(tool, input) == expected)
    }

    @Test func notebookEditUsesNotebookPath() {
        let input: [String: JSONValue] = ["notebook_path": .string("/n/analysis.ipynb")]
        #expect(summary("NotebookEdit", input) == "Edit analysis.ipynb")
    }

    @Test func fileToolWithUnicodeName() {
        let input: [String: JSONValue] = ["file_path": .string("/tmp/ghi chú 📝.md")]
        #expect(summary("Write", input) == "Write ghi chú 📝.md")
    }

    @Test(arguments: ["Edit", "Write", "MultiEdit", "NotebookEdit"])
    func fileToolWithoutPathFallsBackToToolName(tool: String) {
        #expect(summary(tool, ["file_path": .number(1)]) == tool)
        #expect(summary(tool, [:]) == tool)
        #expect(ApprovalFormatter.summary(toolName: tool, toolInput: nil) == tool)
    }

    @Test func webFetchShowsHostAndPath() {
        let input: [String: JSONValue] = [
            "url": .string("https://code.claude.com/docs/en/hooks.md?x=1#top"),
            "prompt": .string("summarize"),
        ]
        #expect(summary("WebFetch", input) == "code.claude.com/docs/en/hooks.md")
    }

    @Test func webFetchWithUnparsableUrlShowsRawValue() {
        #expect(summary("WebFetch", ["url": .string("not a url")]) == "not a url")
    }

    @Test(arguments: [
        ("https://example.com", "example.com"),
        ("https://user:pw@example.com/a", "example.com/a"),
        ("http://user:pw@host .com/p", "host .com/p"),
        ("http://host .com/p", "host .com/p"),
    ])
    func webFetchNeverShowsSchemeOrCredentials(url: String, expected: String) {
        #expect(summary("WebFetch", ["url": .string(url)]) == expected)
    }

    @Test func webFetchWithoutUrlFallsBackToToolName() {
        #expect(summary("WebFetch", ["url": .bool(true)]) == "WebFetch")
    }

    @Test func mcpToolShowsServerAndTool() {
        #expect(summary("mcp__github__create_issue", [:]) == "github: create_issue")
    }

    @Test func mcpToolSplitsOnFirstDoubleUnderscore() {
        #expect(summary("mcp__my_server__do__thing", [:]) == "my_server: do__thing")
    }

    @Test(arguments: ["mcp__", "mcp__server", "mcp____tool", "mcp__server__"])
    func malformedMcpNameFallsBackToGeneric(name: String) {
        #expect(summary(name, [:]) == name)
    }

    @Test func otherToolPrefersDescriptiveKeyOverSortedOrder() {
        let input: [String: JSONValue] = [
            "pattern": .string("TODO"),
            "count": .number(3),
            "glob": .string("*.swift"),
        ]
        #expect(summary("Grep", input) == "Grep TODO")
    }

    @Test func otherToolSkipsEmptyPreferredKeyThenUsesSortedKeys() {
        let input: [String: JSONValue] = [
            "pattern": .string("  "),
            "query": .number(1),
            "zeta": .string("last"),
            "alpha": .string("first"),
        ]
        #expect(summary("Tool", input) == "Tool first")
    }

    @Test func otherToolSkipsEmptyAndNonStringFields() {
        let input: [String: JSONValue] = [
            "a": .string(""),
            "b": .number(1),
            "c": .object(["d": .string("nested")]),
            "e": .string("found"),
        ]
        #expect(summary("Tool", input) == "Tool found")
    }

    @Test(arguments: [nil, JSONValue.null, .string("raw"), .number(1), .array([]), .object([:])])
    func otherToolWithoutStringFieldIsToolName(input: JSONValue?) {
        #expect(ApprovalFormatter.summary(toolName: "Glob", toolInput: input) == "Glob")
    }

    @Test func otherToolValueIsOneLineAndTruncated() {
        let value = "line one\nline two " + String(repeating: "z", count: 300)
        let result = summary("Task", ["description": .string(value)])
        #expect(result.count == 120)
        #expect(result.hasPrefix("Task line one line two z"))
        #expect(!result.contains("\n"))
    }

    @Test func emptyToolNameDoesNotCrash() {
        #expect(ApprovalFormatter.summary(toolName: "", toolInput: nil) == "")
    }

    @Test(arguments: [
        ("Bash", "Run this command?"),
        ("Edit", "Edit this file?"),
        ("MultiEdit", "Edit this file?"),
        ("NotebookEdit", "Edit this file?"),
        ("Write", "Write this file?"),
        ("Read", "Read this file?"),
        ("WebFetch", "Fetch this page?"),
        ("WebSearch", "Search the web?"),
        ("mcp__slack__send_message", "Use send_message?"),
        ("Frobnicate", "Use Frobnicate?"),
    ])
    func promptUsesToolVerb(tool: String, expected: String) {
        #expect(ApprovalFormatter.prompt(toolName: tool) == expected)
    }
}
