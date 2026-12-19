import AppKit
import NotchCore
import Observation

/// One agent's hook wiring as Settings → Agents shows it, plus the Connect and Disconnect
/// actions. Nothing reads the settings file until the first `refresh()`.
@MainActor
@Observable
final class AgentHooksModel {
    /// Nil until the first `refresh()`, so nothing offers to connect before the file was read.
    private(set) var status: HookStatus?
    /// Set by `refresh()`: some ShibaNotch hook, current or not, answers permission requests.
    private(set) var asksTheNotchForPermission = false
    private(set) var lastError: String?
    private(set) var lastBackup: URL?
    @ObservationIgnored let installer: HookInstaller
    /// Why Connect is off for this copy of the app, or nil when it may connect.
    let connectBlocker: String?

    convenience init() {
        self.init(
            installer: HookInstaller(
                settingsURL: Self.claudeSettingsURL, scriptPath: Self.bundledScriptURL.path),
            connectBlocker: Self.bundleBlocker())
    }

    init(installer: HookInstaller, connectBlocker: String?) {
        self.installer = installer
        self.connectBlocker = connectBlocker
    }

    static func codex() -> AgentHooksModel {
        AgentHooksModel(
            installer: .codex(hooksURL: codexHooksURL, scriptPath: bundledScriptURL.path),
            connectBlocker: bundleBlocker())
    }

    static let claudeSettingsURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/settings.json")

    static var codexHooksURL: URL {
        ChatModelCatalog.codexHome.appendingPathComponent("hooks.json")
    }

    static var bundledScriptURL: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/notch-hook.sh")
    }

    var settingsPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = installer.settingsURL.path
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    var canConnect: Bool {
        guard connectBlocker == nil, let status else { return false }
        switch status {
        case .notConnected, .partial, .outdated: return true
        case .connected, .unreadable: return false
        }
    }

    func refresh() {
        status = installer.status()
        asksTheNotchForPermission = installer.asksTheNotchForPermission()
        lastBackup = installer.backups().last
    }

    func connect() {
        guard canConnect else { return }
        perform { () throws(HookInstallerError) in try installer.connect() }
    }

    func disconnect() {
        perform { () throws(HookInstallerError) in try installer.disconnect() }
    }

    func revealBackup() {
        guard let lastBackup else { return }
        NSWorkspace.shared.activateFileViewerSelecting([lastBackup])
    }

    private func perform(_ action: () throws(HookInstallerError) -> HookWriteResult) {
        do {
            _ = try action()
            lastError = nil
        } catch {
            lastError = error.errorDescription
        }
        refresh()
    }

    /// Hooks must point at a copy that stays put: not `swift run`, not a `build/` folder in a
    /// worktree that gets trashed, not a translocated download.
    private static func bundleBlocker() -> String? {
        guard FileManager.default.isExecutableFile(atPath: bundledScriptURL.path) else {
            return "This copy has no notch-hook.sh in its Resources. Install the app with "
                + "scripts/install.sh and connect from there."
        }
        guard GeneralSettingsView.isInstalled else {
            return "Running from \(Bundle.main.bundlePath). Install with scripts/install.sh "
                + "and connect from the installed copy, so hooks never point at a build folder."
        }
        return nil
    }
}
