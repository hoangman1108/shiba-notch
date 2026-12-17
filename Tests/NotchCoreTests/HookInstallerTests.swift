import Foundation
import Testing

@testable import NotchCore

@Suite struct HookInstallerTests {
    private let folder: URL
    private let settings: URL
    private let script = "/Applications/ShibaNotch.app/Contents/Resources/notch-hook.sh"

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("HookInstallerTests-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        settings = folder.appendingPathComponent("settings.json")
    }

    private func installer(
        url: URL? = nil, script: String? = nil, clock: @escaping @Sendable () -> Date = { Date() }
    ) -> HookInstaller {
        HookInstaller(settingsURL: url ?? settings, scriptPath: script ?? self.script, now: clock)
    }

    private func write(_ text: String, to url: URL? = nil) throws {
        try Data(text.utf8).write(to: url ?? settings)
    }

    private func contents(_ url: URL? = nil) throws -> String {
        try String(contentsOf: url ?? settings, encoding: .utf8)
    }

    private func json(_ url: URL? = nil) throws -> OrderedJSON {
        try OrderedJSON.parse(Data(contentsOf: url ?? settings))
    }

    /// Every (event, matcher, command) triple in the file, in file order.
    private func commands(_ url: URL? = nil) throws -> [String] {
        guard case .object(let events) = try json(url)["hooks"] else { return [] }
        return events.flatMap { event in
            (event.value.arrayValue ?? []).flatMap { group in
                (group["hooks"]?.arrayValue ?? []).map { hook in
                    let matcher = group["matcher"]?.stringValue ?? ""
                    return "\(event.key)|\(matcher)|\(hook["command"]?.stringValue ?? "")"
                }
            }
        }
    }

    private var expectedCommands: [String] {
        [
            "PermissionRequest||\(script) approval",
            "UserPromptSubmit||\(script) event",
            "PreToolUse||\(script) event",
            "PreToolUse|AskUserQuestion|\(script) question",
            "Notification||\(script) event",
            "Stop||\(script) event",
            "SessionEnd||\(script) event",
        ]
    }

    private static let unrelated = """
        {
          "$schema": "https://json.schemastore.org/claude-code-settings.json",
          "model": "opus",
          "hooks": {
            "Stop": [
              {
                "matcher": "",
                "hooks": [
                  {
                    "type": "command",
                    "command": "afplay /System/Library/Sounds/Glass.aiff",
                    "timeout": 3
                  }
                ]
              }
            ],
            "PostToolUse": [
              {
                "matcher": "Edit|Write",
                "hooks": [
                  {
                    "type": "command",
                    "command": "~/bin/format.sh"
                  }
                ]
              }
            ]
          },
          "permissions": {
            "allow": [
              "Bash(git status)"
            ]
          }
        }

        """

    @Test func missingFileIsNotConnectedAndConnectCreatesItWithoutBackup() throws {
        #expect(installer().status() == .notConnected)
        let result = try installer().connect()
        #expect(result == .written(backup: nil))
        #expect(try commands() == expectedCommands)
        #expect(installer().status() == .connected)
        #expect(installer().backups().isEmpty)
        #expect(try contents().hasSuffix("}\n"))
    }

    @Test func connectCreatesAMissingParentFolder() throws {
        let nested = folder.appendingPathComponent("fresh/.claude/settings.json")
        try installer(url: nested).connect()
        #expect(try commands(nested) == expectedCommands)
    }

    @Test func emptyAndWhitespaceFilesCountAsAnEmptyObject() throws {
        try write("  \n")
        #expect(installer().status() == .notConnected)
        let result = try installer().connect()
        guard case .written(let backup?) = result else {
            Issue.record("expected a backup, got \(result)")
            return
        }
        #expect(try String(contentsOf: backup, encoding: .utf8) == "  \n")
        #expect(try commands() == expectedCommands)
    }

    @Test func connectAddsHooksAfterUnrelatedOnesAndKeepsEverythingElse() throws {
        try write(Self.unrelated)
        try installer().connect()
        let settings = try json()
        guard case .object(let top) = settings, case .object(let events)? = settings["hooks"] else {
            Issue.record("settings lost its shape")
            return
        }
        #expect(top.map(\.key) == ["$schema", "model", "hooks", "permissions"])
        #expect(events.map(\.key) == [
            "Stop", "PostToolUse", "PermissionRequest", "UserPromptSubmit", "PreToolUse",
            "Notification", "SessionEnd",
        ])
        let stop = try #require(settings["hooks"]?["Stop"]?.arrayValue)
        #expect(stop.count == 2)
        #expect(stop[0]["hooks"]?.arrayValue?.first?["command"]
            == .string("afplay /System/Library/Sounds/Glass.aiff"))
        #expect(settings["permissions"]?["allow"] == .array([.string("Bash(git status)")]))
        #expect(installer().status() == .connected)
    }

    @Test func connectThenDisconnectRestoresTheFileByteForByte() throws {
        try write(Self.unrelated)
        try installer().connect()
        try installer().disconnect()
        #expect(try contents() == Self.unrelated)
        #expect(installer().status() == .notConnected)
    }

    @Test func disconnectOnAFileWithoutHooksKeyDropsTheKeyItAdded() throws {
        let original = "{\n  \"model\": \"opus\"\n}"
        try write(original)
        try installer().connect()
        try installer().disconnect()
        #expect(try contents() == original)
    }

    @Test func reconnectIsANoOpAndNeverDuplicates() throws {
        try write(Self.unrelated)
        try installer().connect()
        let first = try contents()
        let backupsAfterFirst = installer().backups()
        #expect(try installer().connect() == .unchanged)
        #expect(try contents() == first)
        #expect(installer().backups() == backupsAfterFirst)
    }

    @Test func connectCollapsesDuplicatesOfOurHooks() throws {
        try installer().connect()
        var settings = try json()
        var hooks = try #require(settings["hooks"])
        let stop = try #require(hooks["Stop"]?.arrayValue)
        hooks["Stop"] = .array(stop + stop)
        settings["hooks"] = hooks
        try write(settings.formatted() + "\n")
        try installer().connect()
        #expect(try commands() == expectedCommands)
    }

    @Test func anOutdatedCopyStillAsksTheNotchForPermission() throws {
        #expect(!installer().asksTheNotchForPermission())
        let old = "/Users/someone/shiba-notch/hooks/notch-hook.sh"
        try installer(script: old).connect()
        #expect(installer().status() == .outdated(paths: [old]))
        #expect(installer().asksTheNotchForPermission())

        let onlyEvents = #"{"hooks":{"Stop":[{"hooks":[{"type":"command","#
            + #""command":"\#(script) event"}]}]}}"#
        try write(onlyEvents)
        #expect(!installer().asksTheNotchForPermission())
    }

    @Test func oldRepoPathIsOutdatedAndConnectMigratesItInPlace() throws {
        let old = "/Users/someone/shiba-notch/hooks/notch-hook.sh"
        try installer(script: old).connect()
        try installer(script: old).disconnect()
        try write(Self.unrelated)
        try installer(script: old).connect()
        let before = try commands()
        #expect(installer().status() == .outdated(paths: [old]))

        try installer().connect()
        let after = try commands()
        #expect(after == before.map { $0.replacingOccurrences(of: old, with: script) })
        #expect(!(try contents()).contains(old))
        #expect(installer().status() == .connected)
    }

    @Test func partialStatusNamesTheMissingHooks() throws {
        try installer().connect()
        var settings = try json()
        var hooks = try #require(settings["hooks"])
        hooks["SessionEnd"] = nil
        hooks["PreToolUse"] = .array([try #require(hooks["PreToolUse"]?.arrayValue?.first)])
        settings["hooks"] = hooks
        try write(settings.formatted())
        let missing = HookSlot.claudeCode.filter {
            $0.event == "SessionEnd" || $0.matcher == "AskUserQuestion"
        }
        #expect(installer().status() == .partial(missing: missing))
        #expect(missing.map(\.description) == ["PreToolUse (AskUserQuestion)", "SessionEnd"])

        try installer().connect()
        #expect(installer().status() == .connected)
    }

    @Test func disconnectLeavesOtherHooksInTheSameGroupAndEvent() throws {
        let mixed = """
            {
              "hooks": {
                "Stop": [
                  {
                    "matcher": "",
                    "hooks": [
                      {
                        "type": "command",
                        "command": "/old/place/notch-hook.sh event",
                        "timeout": 5
                      },
                      {
                        "type": "command",
                        "command": "say done"
                      }
                    ]
                  },
                  {
                    "matcher": "",
                    "hooks": []
                  }
                ]
              }
            }
            """
        try write(mixed)
        try installer().disconnect()
        let stop = try #require(try json()["hooks"]?["Stop"]?.arrayValue)
        try #require(stop.count == 2)
        #expect(stop[0]["hooks"]?.arrayValue?.map { $0["command"] } == [.string("say done")])
        #expect(stop[1]["hooks"] == .array([]))
    }

    @Test func disconnectWithNothingToRemoveDoesNotWrite() throws {
        try write(Self.unrelated)
        #expect(try installer().disconnect() == .unchanged)
        #expect(installer().backups().isEmpty)
        #expect(try installer(url: folder.appendingPathComponent("none.json")).disconnect()
            == .unchanged)
    }

    @Test(arguments: [
        ("{\"hooks\": {", "not valid JSON"),
        ("[1, 2]", "top level is not an object"),
        ("{\"hooks\": []}", "\"hooks\" is not an object"),
        ("{\"hooks\": {\"Stop\": {}}}", "hooks.Stop is not an array"),
    ])
    func refusesToTouchAFileItCannotRead(text: String, message: String) throws {
        try write(text)
        guard case .unreadable(let detail) = installer().status() else {
            Issue.record("status should be unreadable for \(text)")
            return
        }
        #expect(detail.contains(message))
    }

    @Test(arguments: [
        "{\"hooks\": {",
        "[1, 2]",
        "{\"hooks\": []}",
        "{\"hooks\": {\"Stop\": {}}}",
        "{\"a\": 1,}",
    ])
    func connectAndDisconnectLeaveABadFileAlone(text: String) throws {
        try write(text)
        #expect(throws: HookInstallerError.self) { try installer().connect() }
        #expect(throws: HookInstallerError.self) { try installer().disconnect() }
        #expect(try contents() == text)
        #expect(installer().backups().isEmpty)
    }

    @Test func invalidJSONErrorSaysWhereAndThatTheFileWasLeftAlone() throws {
        try write("{\n  \"a\": 1,\n}")
        #expect {
            try installer().connect()
        } throws: { error in
            let text = (error as? HookInstallerError)?.errorDescription ?? ""
            return text.contains("line 3, column 1") && text.contains("left it alone")
        }
    }

    @Test func keepsOnlyTheNewestFiveBackups() throws {
        let tick = Clock()
        let installer = installer(clock: { tick.next() })
        try write("{}")
        for round in 0..<8 {
            if round.isMultiple(of: 2) {
                try installer.connect()
            } else {
                try installer.disconnect()
            }
        }
        let backups = installer.backups()
        #expect(backups.count == 5)
        #expect(backups.map(\.lastPathComponent) == backups.map(\.lastPathComponent).sorted())
        #expect(backups.first?.lastPathComponent
            == "settings.json.shibanotch-backup-20010101-000003-000")
        #expect(backups.last?.lastPathComponent
            == "settings.json.shibanotch-backup-20010101-000007-000")
    }

    @Test func backupsInTheSameMillisecondGetDistinctNames() throws {
        let fixed = Date(timeIntervalSinceReferenceDate: 0)
        let installer = installer(clock: { fixed })
        try write("{}")
        try installer.connect()
        try installer.disconnect()
        try installer.connect()
        #expect(installer.backups().map(\.lastPathComponent) == [
            "settings.json.shibanotch-backup-20010101-000000-000",
            "settings.json.shibanotch-backup-20010101-000000-000-2",
            "settings.json.shibanotch-backup-20010101-000000-000-3",
        ])
    }

    @Test func aSymlinkedSettingsFileStaysASymlinkAndBackupsSitBesideTheLink() throws {
        let dotfiles = folder.appendingPathComponent("dotfiles")
        try FileManager.default.createDirectory(at: dotfiles, withIntermediateDirectories: true)
        let target = dotfiles.appendingPathComponent("settings.json")
        try write(Self.unrelated, to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        try FileManager.default.createSymbolicLink(at: settings, withDestinationURL: target)

        try installer().connect()

        let link = try FileManager.default.destinationOfSymbolicLink(atPath: settings.path)
        #expect(link == target.path)
        #expect(try commands(target).count == expectedCommands.count + 2)
        let permissions = try FileManager.default.attributesOfItem(atPath: target.path)[
            .posixPermissions] as? Int
        #expect(permissions == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dotfiles.path)
            == ["settings.json"])
        let backup = try #require(installer().backups().first)
        #expect(backup.deletingLastPathComponent().path == folder.path)
        #expect(try String(contentsOf: backup, encoding: .utf8) == Self.unrelated)
    }

    @Test func aDanglingSymlinkIsRefusedAndLeftAsALink() throws {
        let missing = folder.appendingPathComponent("gone/settings.json")
        try FileManager.default.createSymbolicLink(at: settings, withDestinationURL: missing)
        #expect(throws: HookInstallerError.self) { try installer().connect() }
        guard case .unreadable(let detail) = installer().status() else {
            Issue.record("status should be unreadable")
            return
        }
        #expect(detail.contains("symlink"))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: settings.path)
            == missing.path)
    }

    @Test func aDuplicateHooksKeyIsRefused() throws {
        let text = #"{"hooks": {}, "hooks": {}}"#
        try write(text)
        #expect(throws: HookInstallerError.self) { try installer().connect() }
        #expect(try contents() == text)
    }

    @Test func aClockThatStepsBackNeverPrunesTheNewBackup() throws {
        let tick = Clock()
        let forward = installer(clock: { tick.next() })
        try write("{}")
        for round in 0..<5 {
            if round.isMultiple(of: 2) {
                try forward.connect()
            } else {
                try forward.disconnect()
            }
        }
        let past = Date(timeIntervalSinceReferenceDate: -100)
        let result = try installer(clock: { past }).disconnect()
        guard case .written(let backup?) = result else {
            Issue.record("expected a backup, got \(result)")
            return
        }
        #expect(FileManager.default.fileExists(atPath: backup.path))
        #expect(installer().backups().count == 5)
    }

    @Test func scriptPathWithSpacesIsShellQuoted() throws {
        let spaced = "/Users/a b/Applications/ShibaNotch.app/Contents/Resources/notch-hook.sh"
        let installer = installer(script: spaced)
        #expect(installer.command(mode: "event") == "'\(spaced)' event")
        try installer.connect()
        #expect(installer.status() == .connected)
        #expect(self.installer().status() == .outdated(paths: [spaced]))
    }

    @Test func ourModeMatchesOnlyAProgramNamedNotchHook() {
        func mode(_ command: String) -> String? {
            HookInstaller.ourMode(of: .object([.init("command", .string(command))]))
        }
        #expect(mode("/x/notch-hook.sh approval") == "approval")
        #expect(mode("'/a b/notch-hook.sh' event") == "event")
        #expect(mode("notch-hook.sh") == "")
        #expect(mode("bash /x/notch-hook.sh event") == nil)
        #expect(mode("/x/notch-hook.sh.bak event") == nil)
        #expect(mode("echo notch-hook.sh") == nil)
    }
}

/// Hands out one second later on every call, starting at the reference date.
private final class Clock: @unchecked Sendable {
    private var seconds = 0.0
    private let lock = NSLock()

    func next() -> Date {
        lock.withLock {
            defer { seconds += 1 }
            return Date(timeIntervalSinceReferenceDate: seconds)
        }
    }
}
