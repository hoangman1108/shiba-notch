import Foundation
import Testing

@testable import NotchCore

extension SessionFocuser {
    static func action(for target: FocusTarget, agent: ChatAgent = .claude) -> FocusAction {
        action(for: target, agent: agent) { _ in nil }
    }

    static func appName(for target: FocusTarget, agent: ChatAgent = .claude) -> String {
        appName(for: target, agent: agent) { _ in nil }
    }
}

@Suite struct SessionFocuserTests {
    private let ghostty = FocusApp(name: "Ghostty", bundleID: "com.mitchellh.ghostty")

    @Test func desktopSessionOpensTheContinueURL() throws {
        let id = "local_0259fd01-51f9-40d0-9f78-1067df784ff6"
        let action = SessionFocuser.action(for: FocusTarget(
            hostSessionId: id,
            entrypoint: "claude-desktop",
            termProgram: "ghostty",
            tmuxPane: "%3"
        ))
        let url = try #require(URL(string: "claude://code/continue?session=\(id)"))
        #expect(action == .openURL(url))
    }

    @Test(arguments: [
        "local_",
        "local_abc\n",
        "local_abc def",
        "local_abc&session=x",
        "local_abc/../x",
        "cse_abc",
        "LOCAL_abc",
        " local_abc",
        "local_" + String(repeating: "a", count: 65),
    ])
    func invalidHostSessionIDFallsThroughToTmux(id: String) {
        let target = FocusTarget(hostSessionId: id, entrypoint: "claude-desktop", tmuxPane: "%3")
        #expect(SessionFocuser.action(for: target) == .tmux(pane: "%3", thenActivate: nil))
    }

    @Test(arguments: [nil, "cli", "sdk-ts", "", "Claude-Desktop"] as [String?])
    func hostSessionIDOutsideTheDesktopAppFallsThrough(entrypoint: String?) {
        let target = FocusTarget(
            hostSessionId: "local_0259fd01-51f9-40d0-9f78-1067df784ff6",
            entrypoint: entrypoint,
            termProgram: "ghostty"
        )
        #expect(SessionFocuser.action(for: target) == .activate(ghostty))
    }

    @Test func longestValidHostSessionIDIsAccepted() throws {
        let id = "local_" + String(repeating: "a", count: 64)
        let url = try #require(URL(string: "claude://code/continue?session=\(id)"))
        let target = FocusTarget(hostSessionId: id, entrypoint: "claude-desktop")
        #expect(SessionFocuser.action(for: target) == .openURL(url))
    }

    @Test func tmuxPaneSwitchesThenActivatesTheOuterTerminal() {
        let target = FocusTarget(termProgram: "ghostty", tmuxPane: "%12")
        let action = SessionFocuser.action(for: target)
        #expect(action == .tmux(pane: "%12", thenActivate: ghostty))
    }

    /// tmux sets TERM_PROGRAM=tmux in its panes, which names no app to activate.
    @Test func tmuxPaneInsideTmuxTermProgramActivatesNothing() {
        let action = SessionFocuser.action(for: FocusTarget(termProgram: "tmux", tmuxPane: "%0"))
        #expect(action == .tmux(pane: "%0", thenActivate: nil))
    }

    @Test(arguments: ["3", "%", "%3 ", "%3\n", "%3;kill-server", "-t%3", "%a", "%-1"])
    func invalidPaneFallsThroughToTermProgram(pane: String) {
        let action = SessionFocuser.action(for: FocusTarget(termProgram: "ghostty", tmuxPane: pane))
        #expect(action == .activate(ghostty))
    }

    @Test(arguments: [
        ("ghostty", "com.mitchellh.ghostty"),
        ("iTerm.app", "com.googlecode.iterm2"),
        ("Apple_Terminal", "com.apple.Terminal"),
        ("WezTerm", "com.github.wez.wezterm"),
        ("vscode", "com.microsoft.VSCode"),
        ("rex", "com.superlogical.rex"),
    ])
    func knownTermProgramActivatesItsApp(termProgram: String, bundleID: String) {
        let action = SessionFocuser.action(for: FocusTarget(termProgram: termProgram))
        guard case let .activate(app) = action else {
            Issue.record("expected .activate, got \(action)")
            return
        }
        #expect(app.bundleID == bundleID)
    }

    @Test(arguments: ["tmux", "Hyper", "", "GHOSTTY"])
    func unknownTermProgramActivatesClaude(termProgram: String) {
        let action = SessionFocuser.action(for: FocusTarget(termProgram: termProgram))
        #expect(action == .activate(.claude))
    }

    private static let cmux = FocusApp(name: "cmux", bundleID: "com.cmuxterm.app")

    private func action(for target: FocusTarget) -> FocusAction {
        SessionFocuser.action(for: target) { $0 == Self.cmux.bundleID ? Self.cmux : nil }
    }

    @Test(arguments: ["ghostty", "Hyper", nil] as [String?])
    func installedBundleIDWinsOverTermProgram(termProgram: String?) {
        let target = FocusTarget(termProgram: termProgram, appBundleId: "com.cmuxterm.app")
        #expect(action(for: target) == .activate(Self.cmux))
        let name = SessionFocuser.appName(for: target) { _ in Self.cmux }
        #expect(name == "cmux")
    }

    @Test func termProgramWinsOverTheInheritedIDOfAnotherKnownTerminal() {
        let target = FocusTarget(termProgram: "WezTerm", appBundleId: ghostty.bundleID)
        let action = SessionFocuser.action(for: target) { _ in ghostty }
        #expect(action == .activate(FocusApp(name: "WezTerm", bundleID: "com.github.wez.wezterm")))
    }

    @Test func aCodexInsideTheClaudeAppOpensClaude() {
        let target = FocusTarget(appBundleId: FocusApp.claude.bundleID)
        let action = SessionFocuser.action(for: target, agent: .codex) { _ in .claude }
        #expect(action == .activate(.claude))
    }

    @Test func rexIgnoresTheBundleIDOfTheTerminalThatStartedItsServer() {
        let target = FocusTarget(termProgram: "rex", appBundleId: "com.cmuxterm.app")
        #expect(action(for: target) == .activate(.rex))
    }

    @Test func bundleIDOfAnAppNotInstalledFallsBackToTermProgram() {
        let target = FocusTarget(termProgram: "ghostty", appBundleId: "no.such.app")
        #expect(action(for: target) == .activate(ghostty))
    }

    @Test(arguments: [
        "", "com.cmuxterm.app\n", "../cmux", "com cmux", String(repeating: "a", count: 156),
    ])
    func invalidBundleIDIsNeverLookedUp(id: String) {
        let target = FocusTarget(termProgram: "ghostty", appBundleId: id)
        let action = SessionFocuser.action(for: target) { _ in Self.cmux }
        #expect(action == .activate(ghostty))
    }

    /// A tmux server keeps the environment of the terminal that started it, which may not be
    /// the one attached now.
    @Test func tmuxPaneIgnoresTheBundleID() {
        let target = FocusTarget(
            termProgram: "tmux", appBundleId: "com.cmuxterm.app", tmuxPane: "%3")
        #expect(action(for: target) == .tmux(pane: "%3", thenActivate: nil))
    }

    @Test func desktopSessionIgnoresTheBundleID() throws {
        let target = FocusTarget(
            hostSessionId: "local_a", entrypoint: "claude-desktop",
            appBundleId: "com.cmuxterm.app")
        let url = try #require(URL(string: "claude://code/continue?session=local_a"))
        #expect(action(for: target) == .openURL(url))
    }

    @Test func emptyTargetActivatesClaude() {
        #expect(SessionFocuser.action(for: FocusTarget()) == .activate(.claude))
    }
}
