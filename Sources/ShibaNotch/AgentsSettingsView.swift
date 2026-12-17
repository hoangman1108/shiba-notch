import NotchCore
import SwiftUI

struct AgentsSettingsView: View {
    let hooks: AgentHooksModel
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        Form {
            Section("Claude Code") {
                LabeledContent("Status") { StatusLabel(status: hooks.status) }
                    .background(ThinScroller())
                if let detail = statusDetail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                LabeledContent("Settings file") {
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
            }
            Section("Codex") {
                LabeledContent("Status", value: "Coming soon")
                Text("ShibaNotch does not read Codex events yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { hooks.refresh() }
        .onChange(of: appearsActive) { _, active in
            if active { hooks.refresh() }
        }
    }

    private var actions: some View {
        HStack {
            Button(connectTitle) { hooks.connect() }
                .disabled(!hooks.canConnect)
                .keyboardShortcut(hooks.canConnect ? .defaultAction : nil)
            Button("Disconnect") { hooks.disconnect() }
                .disabled(!(hooks.status?.hasOurHooks ?? false))
            Spacer()
            Button("Reveal Backup") { hooks.revealBackup() }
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
            "Connect adds ShibaNotch's hooks to the settings file and backs it up first."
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
