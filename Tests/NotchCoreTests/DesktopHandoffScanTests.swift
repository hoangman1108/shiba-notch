import Foundation
import Testing

@testable import NotchCore

@Suite struct DesktopHandoffScanTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)

    private func write(_ lines: [String], session: String, folder: String) throws {
        let directory = root.appendingPathComponent(folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(lines.joined(separator: "\n").utf8)
            .write(to: directory.appendingPathComponent("\(session).jsonl"))
    }

    @Test func findsOnlySessionsClaudeDesktopWroteTo() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write(
            [#"{"entrypoint":"sdk-cli","type":"user"}"#,
             #"{"entrypoint":"claude-desktop","type":"user"}"#],
            session: "moved", folder: "-Users-you-code-api")
        try write(
            [#"{"entrypoint":"sdk-cli","type":"user"}"#, #"{"entrypoint":"cli"}"#],
            session: "notch-only", folder: "-Users-you-code-webapp")

        let found = DesktopHandoffScan.sessionsInDesktop(
            ["moved", "notch-only", "no-transcript"], projectsFolder: root)

        #expect(found == ["moved"])
    }

    @Test func missingProjectsFolderFindsNothing() {
        #expect(DesktopHandoffScan.sessionsInDesktop(["a"], projectsFolder: root).isEmpty)
    }
}
