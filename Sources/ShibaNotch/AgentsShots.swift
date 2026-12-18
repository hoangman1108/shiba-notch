#if DEBUG
import AppKit
import NotchCore
import SwiftUI

/// Renders Settings → Agents in each hook status, Settings → What's new, and the Inbox's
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
                try ReadmeShots.capture(scene.view, size: scene.size).write(to: url)
                print("wrote \(url.path)")
            }
        } catch {
            FileHandle.standardError.write(Data("agents-shots failed: \(error)\n".utf8))
            exit(1)
        }
    }

    private struct Scene {
        let name: String
        let size: CGSize
        let view: AnyView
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
            let view = SettingsView(model: model, selection: selection)
                .background(Color(nsColor: .windowBackgroundColor))
            return Scene(name: "agents-\(name)", size: CGSize(width: 480, height: 720),
                         view: AnyView(view))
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
            whatsNew(),
        ]
    }

    private static func removeEvents(_ events: [String], from url: URL) throws {
        var settings = try OrderedJSON.parse(Data(contentsOf: url))
        var hooks = settings["hooks"] ?? .object([])
        for event in events { hooks[event] = nil }
        settings["hooks"] = hooks
        try Data(settings.formatted().utf8).write(to: url)
    }

    /// Screenshots show only when the binary runs inside a bundle with Resources/WhatsNew.
    private static func whatsNew() -> Scene {
        let selection = SettingsSelection()
        selection.tab = .whatsNew
        let view = SettingsView(model: AppModel(), selection: selection)
            .background(Color(nsColor: .windowBackgroundColor))
        return Scene(name: "settings-whats-new", size: CGSize(width: 480, height: 640),
                     view: AnyView(view))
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
        return Scene(name: "inbox-first-run", size: CGSize(width: 420, height: 170),
                     view: AnyView(view))
    }
}
#endif
