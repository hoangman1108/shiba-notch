import Foundation
import Testing

@testable import NotchCore

/// A stand-in for `simctl io recordVideo`: it runs until SIGINT, then writes the movie (or,
/// with `FAIL` set, exits with an error the way simctl does when no frame arrived).
@MainActor
struct SimRecordingTests {
    private static let script = #"""
        #!/bin/bash
        out="${@: -1}"
        printf '%s\n' "$*" > "$(dirname "$out")/arguments"
        if [[ -n "${FAIL-}" ]]; then
          trap 'echo "Error: no frames were recorded" >&2; exit 2' INT
        else
          trap 'echo movie > "$out"; exit 0' INT
        fi
        echo "Recording started" >&2
        touch "$(dirname "$out")/started"
        sleep 30 >/dev/null 2>&1 &
        wait $!
        """#

    private func fake(failing: Bool) throws -> (folder: URL, command: [String]) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("sim-record-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let executable = folder.appendingPathComponent("fake-simctl")
        let body = failing ? Self.script.replacingOccurrences(
            of: "${FAIL-}", with: "yes") : Self.script
        try body.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: executable.path)
        return (folder, [executable.path, "simctl"])
    }

    /// SIGINT before bash installs its trap would kill the fake outright.
    private func waitUntilStarted(_ folder: URL) async throws {
        let marker = folder.appendingPathComponent("started").path
        try await waitFor { FileManager.default.fileExists(atPath: marker) }
    }

    @Test func stopInterruptsAndReturnsTheFinishedMovie() async throws {
        let (folder, command) = try fake(failing: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("take.mov")
        let recording = try SimRecording(udid: "U", file: file, command: command)
        try await waitUntilStarted(folder)
        #expect(try await recording.stop() == file)
        #expect(try String(contentsOf: file, encoding: .utf8) == "movie\n")
        let arguments = try String(
            contentsOf: folder.appendingPathComponent("arguments"), encoding: .utf8)
        #expect(arguments == "simctl io U recordVideo --codec=h264 --force \(file.path)\n")
    }

    @Test func aFailedRecordingReportsSimctlsLastLine() async throws {
        let (folder, command) = try fake(failing: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("take.mov")
        let recording = try SimRecording(udid: "U", file: file, command: command)
        try await waitUntilStarted(folder)
        await #expect(throws: SimctlError.failed("Error: no frames were recorded")) {
            try await recording.stop()
        }
    }

    @Test func aMissingExecutableMeansXcodeIsMissing() {
        #expect(throws: SimctlError.xcodeMissing) {
            try SimRecording(
                udid: "U", file: URL(filePath: "/tmp/x.mov"), command: ["/nonexistent/xcrun"])
        }
    }
}
