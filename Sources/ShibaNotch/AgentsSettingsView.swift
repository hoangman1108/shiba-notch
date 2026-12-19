import NotchCore
import SwiftUI

struct AgentsSettingsView: View {
    let model: AppModel
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        Form {
            AgentHooksSection(
                title: "Claude Code", fileLabel: "Settings file", hooks: model.agentHooks,
                isPrimary: true)
            AgentHooksSection(title: "Codex", fileLabel: "Hooks file", hooks: model.codexHooks) {
                Text("Codex runs a new or changed hook only after you trust it. After Connect "
                    + "or Update, the next Codex session asks you to review the ShibaNotch hooks. "
                    + "In a session that is already open, type /hooks.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Agent files") {
                Toggle("Keep agent screenshots", isOn: Binding(
                    get: { model.keepAgentFiles },
                    set: { model.keepAgentFiles = $0 }
                ))
                Text("Off: screenshots and files sent with the shiba command are deleted when "
                    + "their session ends or their card is closed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Open folder") { ConfigFolder.open(model.agentFiles.root) }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
        .onChange(of: appearsActive) { _, active in
            if active { refresh() }
        }
    }

    private func refresh() {
        model.agentHooks.refresh()
        model.codexHooks.refresh()
    }
}

private struct AgentHooksSection<Footer: View>: View {
    let title: String
    let fileLabel: String
    let hooks: AgentHooksModel
    /// Return presses this section's Connect; only one section may claim it.
    let isPrimary: Bool
    @ViewBuilder var footer: Footer

    init(title: String, fileLabel: String, hooks: AgentHooksModel, isPrimary: Bool = false,
         @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        self.title = title
        self.fileLabel = fileLabel
        self.hooks = hooks
        self.isPrimary = isPrimary
        self.footer = footer()
    }

    var body: some View {
        Section(title) {
            LabeledContent("Status") { StatusLabel(status: hooks.status) }
                .background(ThinScroller())
            if let detail = statusDetail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            LabeledContent(fileLabel) {
                Text(hooks.settingsPath)
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            actions
            if let blocker = hooks.connectBlocker {
                Text(blocker).font(.caption).foregroundStyle(.secondary)
            }
            if let error = hooks.lastError {
                Text(error)
                    .foregroundStyle(Theme.statusDanger)
                    .textSelection(.enabled)
            }
            footer
        }
    }

    private var actions: some View {
        HStack {
            Button(connectTitle) { hooks.connect() }
                .disabled(!hooks.canConnect)
                .keyboardShortcut(isPrimary && hooks.canConnect ? .defaultAction : nil)
            Button("Disconnect") { hooks.disconnect() }
                .disabled(!(hooks.status?.hasOurHooks ?? false))
            Spacer()
            Button("Reveal backup") { hooks.revealBackup() }
                .disabled(hooks.lastBackup == nil)
                .help(hooks.lastBackup?.path ?? "No backup yet")
        }
    }

    private var connectTitle: String {
        switch hooks.status {
        case .partial, .outdated: "Update"
        default: "Connect"
        }
    }

    private var statusDetail: String? {
        switch hooks.status {
        case nil, .notConnected:
            "Connect adds ShibaNotch's hooks to the \(fileLabel.lowercased()) and backs it up "
                + "first."
        case .connected:
            "Every hook runs \(hooks.installer.scriptPath)."
        case let .partial(missing):
            "Missing: \(missing.map(\.description).joined(separator: ", "))."
        case let .outdated(paths):
            "Hooks run \(paths.joined(separator: ", ")). Update points them at this app."
        case let .unreadable(message):
            message
        }
    }
}

private struct StatusLabel: View {
    let status: HookStatus?

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(title)
        }
    }

    private var title: String {
        switch status {
        case nil: "Checking…"
        case .notConnected: "Not connected"
        case .connected: "Connected"
        case .partial: "Partially connected"
        case .outdated: "Outdated"
        case .unreadable: "Can't read settings"
        }
    }

    private var color: Color {
        switch status {
        case nil, .notConnected: Theme.statusNeutral
        case .connected: Theme.statusSuccess
        case .partial, .outdated: Theme.statusAttention
        case .unreadable: Theme.statusDanger
        }
    }
}
