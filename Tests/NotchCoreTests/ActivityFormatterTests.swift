import Foundation
import Testing

@testable import NotchCore

@Suite struct ActivityFormatterTests {
    func label(_ tool: String, _ fields: [String: JSONValue] = [:]) -> String {
        ActivityFormatter.label(toolName: tool, toolInput: .object(fields))
    }

    @Test(arguments: [
        ("Read", "file_path", "Reading Navigation.swift"),
        ("Edit", "file_path", "Editing Navigation.swift"),
        ("MultiEdit", "file_path", "Editing Navigation.swift"),
        ("Write", "file_path", "Writing Navigation.swift"),
        ("NotebookEdit", "notebook_path", "Editing Navigation.swift"),
    ])
    func fileToolsShowLastPathComponent(tool: String, key: String, expected: String) {
        let path = JSONValue.string("/Users/shiba/app/Sources/Navigation.swift")
        #expect(label(tool, [key: path]) == expected)
    }

    @Test func trailingSlashStillGivesName() {
        #expect(label("Read", ["file_path": .string("/tmp/dir/")]) == "Reading dir")
    }

    @Test func rootPathFallsBack() {
        #expect(label("Read", ["file_path": .string("/")]) == "Reading a file")
    }

    @Test func bashShowsCommand() {
        #expect(label("Bash", ["command": .string("npm run dev")]) == "Running npm run dev")
    }

    @Test func bashKeepsFirstLineOnly() {
        let command = "\n  git   status\ncat secrets.env\n"
        #expect(label("Bash", ["command": .string(command)]) == "Running git status")
    }

    @Test func bashClipsLongCommandTo40Characters() {
        let command = String(repeating: "a", count: 200)
        let result = label("Bash", ["command": .string(command)])
        #expect(result == "Running " + String(repeating: "a", count: 39) + "…")
    }

    @Test func bashAt40CharactersIsUnchanged() {
        let command = String(repeating: "b", count: 40)
        #expect(label("Bash", ["command": .string(command)]) == "Running " + command)
    }

    @Test(arguments: ["Grep", "Glob"])
    func searchToolsShowPattern(tool: String) {
        #expect(label(tool, ["pattern": .string("TODO\\(human\\)")]) == "Searching TODO\\(human\\)")
    }

    @Test func webSearchShowsQuery() {
        #expect(label("WebSearch", ["query": .string("swift  spring")]) == "Searching swift spring")
    }

    @Test func webFetchShowsHostOnly() {
        let url = JSONValue.string("https://user:pw@docs.example.com/a/b?token=secret")
        #expect(label("WebFetch", ["url": url]) == "Fetching docs.example.com")
    }

    @Test func webFetchWithoutHostFallsBack() {
        #expect(label("WebFetch", ["url": .string("not a url")]) == "Fetching a page")
    }

    @Test func mcpToolShowsShortName() {
        #expect(label("mcp__context7__query-docs") == "query-docs")
    }

    @Test func malformedMcpNameIsTreatedAsUnknown() {
        #expect(label("mcp__context7") == "Using mcp__context7")
    }

    @Test func subagentAndTodoHaveFixedLabels() {
        #expect(label("Task", ["prompt": .string("secret plan")]) == "Running a subagent")
        #expect(label("Agent") == "Running a subagent")
        #expect(label("TodoWrite", ["todos": .array([])]) == "Updating todos")
    }

    @Test func unknownToolNeverShowsInput() {
        #expect(label("Frobnicate", ["content": .string("file body")]) == "Using Frobnicate")
    }

    @Test(arguments: [
        ("Bash", "Running a command"),
        ("Read", "Reading a file"),
        ("Edit", "Editing a file"),
        ("Write", "Writing a file"),
        ("NotebookEdit", "Editing a notebook"),
        ("Grep", "Searching files"),
        ("WebSearch", "Searching the web"),
        ("WebFetch", "Fetching a page"),
    ])
    func missingFieldsFallBackToVerb(tool: String, expected: String) {
        #expect(label(tool) == expected)
        #expect(ActivityFormatter.label(toolName: tool, toolInput: nil) == expected)
        #expect(label(tool, ["command": .number(1), "file_path": .string("  ")]) == expected)
    }

    @Test func wholeLabelIsCapped() {
        let name = String(repeating: "n", count: 100) + ".swift"
        let result = label("Edit", ["file_path": .string("/x/" + name)])
        #expect(result.count == ActivityFormatter.labelLimit)
        #expect(result.hasSuffix("…"))
    }
}
