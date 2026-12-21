import Foundation

/// An app the notch can bring to the front. Activation goes by bundle id because localized
/// names differ from TERM_PROGRAM values (iTerm.app runs as "iTerm2").
public struct FocusApp: Sendable, Equatable {
    public let name: String
    public let bundleID: String

    public init(name: String, bundleID: String) {
        self.name = name
        self.bundleID = bundleID
    }

    public static let claude = FocusApp(name: "Claude", bundleID: "com.anthropic.claudefordesktop")
    /// The desktop app that runs Codex sessions ships as ChatGPT under Codex's bundle id.
    public static let codex = FocusApp(name: "ChatGPT", bundleID: "com.openai.codex")
    static let rex = FocusApp(name: "Rex", bundleID: "com.superlogical.rex")
}

public enum FocusAction: Sendable, Equatable {
    case openURL(URL)
    /// `thenActivate` is nil when the terminal around tmux is unknown.
    case tmux(pane: String, thenActivate: FocusApp?)
    case activate(FocusApp)
}

/// Turns hook-reported data into an action. Every value is validated here because it comes
/// from a hook payload, and it ends up in a URL or a tmux argument.
public enum SessionFocuser {
    /// Looks up a bundle id; nil when no such app is installed.
    public typealias InstalledApp = (String) -> FocusApp?

    /// TERM_PROGRAM values of terminals the notch knows how to activate. Inside tmux the value is
    /// "tmux", which is deliberately absent: it names no app.
    static let terminals: [String: FocusApp] = [
        "ghostty": FocusApp(name: "Ghostty", bundleID: "com.mitchellh.ghostty"),
        "iTerm.app": FocusApp(name: "iTerm", bundleID: "com.googlecode.iterm2"),
        "Apple_Terminal": FocusApp(name: "Terminal", bundleID: "com.apple.Terminal"),
        "WezTerm": FocusApp(name: "WezTerm", bundleID: "com.github.wez.wezterm"),
        "vscode": FocusApp(name: "Visual Studio Code", bundleID: "com.microsoft.VSCode"),
        "rex": .rex,
    ]

    static let desktopEntrypoint = "claude-desktop"

    public static func action(
        for target: FocusTarget, agent: ChatAgent = .claude,
        installedApp: InstalledApp
    ) -> FocusAction {
        // A CLI started from inside a desktop session can inherit the host id; only a session
        // the desktop app runs itself should open the desktop app.
        if target.entrypoint == desktopEntrypoint, let id = target.hostSessionId,
            isValidHostSessionID(id), let url = URL(string: "claude://code/continue?session=\(id)")
        {
            return .openURL(url)
        }
        let terminal = target.termProgram.flatMap { terminals[$0] }
        if let pane = target.tmuxPane, isValidPane(pane) {
            return .tmux(pane: pane, thenActivate: terminal)
        }
        let app = hostApp(of: target, named: terminal, installedApp: installedApp)
        return .activate(app ?? (agent == .codex ? .codex : .claude))
    }

    /// The bundle id goes first because terminals borrow TERM_PROGRAM: cmux says "ghostty" and
    /// Cursor "vscode". But an app started from another terminal's shell can inherit that
    /// terminal's id, so when both name a known terminal and disagree, TERM_PROGRAM is newer.
    /// Rex's shells belong to a server that can inherit any id, so there only the name counts.
    private static func hostApp(
        of target: FocusTarget, named: FocusApp?, installedApp: InstalledApp
    ) -> FocusApp? {
        if named == .rex { return named }
        guard let id = target.appBundleId, isValidBundleID(id) else { return named }
        if let named, terminals.values.contains(where: { $0.bundleID == id }) { return named }
        return installedApp(id) ?? named
    }

    /// The app "Open session" brings forward, for an "Open in Ghostty" label.
    public static func appName(
        for target: FocusTarget, agent: ChatAgent = .claude,
        installedApp: InstalledApp
    ) -> String {
        switch action(for: target, agent: agent, installedApp: installedApp) {
        case .openURL: FocusApp.claude.name
        case let .tmux(_, app): app?.name ?? "tmux"
        case let .activate(app): app.name
        }
    }

    // wholeMatch, not an anchored NSRegularExpression: there `$` also matches before a trailing
    // newline, which would let "local_x\n" into the URL.
    static func isValidHostSessionID(_ id: String) -> Bool {
        id.wholeMatch(of: /local_[A-Za-z0-9-]{1,64}/) != nil
    }

    static func isValidBundleID(_ id: String) -> Bool {
        id.wholeMatch(of: /[A-Za-z0-9.-]{1,155}/) != nil
    }

    static func isValidPane(_ pane: String) -> Bool {
        pane.wholeMatch(of: /%[0-9]+/) != nil
    }
}
