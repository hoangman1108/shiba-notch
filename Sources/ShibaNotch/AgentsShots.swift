#if DEBUG
import AppKit
import NotchCore
import SwiftUI

/// Renders Settings → Agents in each hook status, the other Settings pages, and the Inbox's
/// first-run link, from settings files it writes under the output folder. Never reads or writes
/// `~/.claude/settings.json` or `~/.codex/hooks.json`.
@MainActor
enum AgentsShots {
    static let flag = "--agents-shots"

    private static let script = "/Users/you/Applications/ShibaNotch.app/Contents/Resources/"
        + "notch-hook.sh"
    private static let oldScript = "/Users/you/code/shiba-notch/hooks/notch-hook.sh"

    static func run(outputDirectory: URL) {
        do {
            let fixtures = outputDirectory.appendingPathComponent("fixtures")
            try FileManager.default.createDirectory(at: fixtures, withIntermediateDirectories: true)
            for scene in try scenes(in: fixtures) {
                let url = outputDirectory.appendingPathComponent("\(scene.name).png")
                try scene.capture().write(to: url)
                print("wrote \(url.path)")
            }
        } catch {
            FileHandle.standardError.write(Data("agents-shots failed: \(error)\n".utf8))
            exit(1)
        }
    }

    private struct Scene {
        let name: String
        let capture: @MainActor () throws -> Data
    }

    private static func scenes(in fixtures: URL) throws -> [Scene] {
        func settings(_ name: String, blocker: String? = nil, connectCodex: Bool = false,
                      prepare: (HookInstaller) throws -> Void) throws -> Scene {
            let url = fixtures.appendingPathComponent("\(name)/settings.json")
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let installer = HookInstaller(settingsURL: url, scriptPath: script)
            try prepare(installer)
            let model = AppModel()
            model.agentHooks = AgentHooksModel(installer: installer, connectBlocker: blocker)
            let codex = HookInstaller.codex(
                hooksURL: url.deletingLastPathComponent().appendingPathComponent("hooks.json"),
                scriptPath: script)
            if connectCodex { try codex.connect() }
            model.codexHooks = AgentHooksModel(installer: codex, connectBlocker: blocker)
            let selection = SettingsSelection()
            selection.tab = .agents
            return Scene(name: "agents-\(name)") {
                try captureSettings(model: model, selection: selection)
            }
        }
        return [
            try settings("not-connected") { _ in },
            try settings("connected", connectCodex: true) { try $0.connect() },
            try settings("partial") { installer in
                try installer.connect()
                try removeEvents(["Stop", "SessionEnd"], from: installer.settingsURL)
            },
            try settings("outdated") { installer in
                try HookInstaller(settingsURL: installer.settingsURL, scriptPath: oldScript)
                    .connect()
            },
            try settings("invalid-json") { installer in
                try Data("{\n  \"hooks\": {\n}".utf8).write(to: installer.settingsURL)
            },
            try settings("from-build-folder",
                         blocker: "Running from /Users/you/code/shiba-notch/build/"
                            + "ShibaNotch.app. Install with scripts/install.sh and connect "
                            + "from the installed copy, so hooks never point at a build folder."
            ) { _ in },
            inbox(settingsURL: fixtures.appendingPathComponent("inbox/settings.json")),
        ] + SettingsTab.allCases.filter { $0 != .agents }.map(page)
    }

    private static func removeEvents(_ events: [String], from url: URL) throws {
        var settings = try OrderedJSON.parse(Data(contentsOf: url))
        var hooks = settings["hooks"] ?? .object([])
        for event in events { hooks[event] = nil }
        settings["hooks"] = hooks
        try Data(settings.formatted().utf8).write(to: url)
    }

    /// What's new pictures show only when the binary runs inside a bundle with Resources/WhatsNew.
    private static func page(_ tab: SettingsTab) -> Scene {
        let selection = SettingsSelection()
        selection.tab = tab
        return Scene(name: "settings-\(tab.rawValue)") {
            try captureSettings(model: AppModel(), selection: selection)
        }
    }

    /// The real window through the window server, because `cacheDisplay` leaves the sidebar's
    /// glass blank. Opens behind other windows; needs the Screen Recording permission.
    private static func captureSettings(
        model: AppModel, selection: SettingsSelection
    ) throws -> Data {
        let window = SettingsWindowController.makeWindow(model: model, selection: selection)
        window.appearance = NSAppearance(named: .darkAqua)
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("settings-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        let capture = try Process.run(
            URL(filePath: "/usr/sbin/screencapture"),
            arguments: ["-x", "-o", "-l", "\(window.windowNumber)", url.path])
        capture.waitUntilExit()
        guard capture.terminationStatus == 0 else { throw ShotError.noPNG(SettingsView.size) }
        return try Data(contentsOf: url)
    }

    private static func inbox(settingsURL: URL) -> Scene {
        let model = AppModel()
        model.agentHooks = AgentHooksModel(
            installer: HookInstaller(settingsURL: settingsURL, scriptPath: script),
            connectBlocker: nil)
        let view = InboxSection(model: model)
            .padding(16)
            .frame(width: 420)
            .background(Theme.notchBackground)
            .environment(\.colorScheme, .dark)
        return Scene(name: "inbox-first-run") {
            try ReadmeShots.capture(view, size: CGSize(width: 420, height: 170))
        }
    }
}
#endif
