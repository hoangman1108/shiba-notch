import AppKit
import NotchCore
import SwiftUI

/// One reusable Settings window. The app is an accessory with no Dock icon, so showing it must
/// also activate the app, or the window opens behind whatever is in front.
@MainActor
final class SettingsWindowController {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(
            rootView: SettingsView(model: model)
        ))
        window.title = "ShibaNotch Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}

struct SettingsView: View {
    let model: AppModel
    @AppStorage(AvatarStyle.defaultsKey) private var avatarStyle: AvatarStyle = .pixel
    @AppStorage(FinishedMood.defaultsKey) private var finishedMood: FinishedMood = .dark
    @State private var loginItem = LoginItem()
    @Environment(\.appearsActive) private var appearsActive

    private static let previewPhases: [AgentPhase] = [
        .idle, .working, .waitingForApproval, .needsInput,
    ]

    var body: some View {
        Form {
            loginSection
            Section("Avatars") {
                Picker("Style", selection: $avatarStyle) {
                    Text("Pixel").tag(AvatarStyle.pixel)
                    Text("Dots").tag(AvatarStyle.dots)
                }
                .pickerStyle(.segmented)
                avatarPreview
            }
            Section("Finished") {
                Picker("Mood", selection: $finishedMood) {
                    Text("Dark · martini").tag(FinishedMood.dark)
                    Text("Bright · lily").tag(FinishedMood.bright)
                }
                .pickerStyle(.segmented)
                finishedPreview
            }
            Section("Completion alerts") {
                Toggle("Show a banner when a turn of 20 s or more finishes", isOn: Binding(
                    get: { model.alertsEnabled },
                    set: { model.setAlertsEnabled($0) }
                ))
            }
            Section("Config file") {
                LabeledContent("Path") {
                    Text(NotchConfig.fileURL.path)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let error = model.configError {
                    Text(error).foregroundStyle(Theme.statusDanger)
                }
                HStack {
                    Button("Open folder") { ConfigFolder.open() }
                    Button("Reload") { model.reloadConfig() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: appearsActive) { _, active in
            if active { loginItem.refresh() }
        }
    }

    private var loginSection: some View {
        Section("Startup") {
            Toggle("Open at login", isOn: Binding(
                get: { loginItem.isOn },
                set: { loginItem.setOn($0) }
            ))
            LabeledContent("Status", value: loginItem.statusText)
            if let error = loginItem.lastError {
                Text(error).foregroundStyle(Theme.statusDanger)
            }
            if !Self.isInstalled {
                // SMAppService registers whichever bundle is running, so a build/ copy would
                // tie the login item to a worktree that may be trashed later.
                Text("Running from \(Bundle.main.bundlePath). Install with scripts/install.sh "
                    + "before turning this on.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("Open Login Items Settings…") { loginItem.openSystemSettings() }
        }
    }

    private static var isInstalled: Bool {
        let parent = Bundle.main.bundleURL.deletingLastPathComponent().lastPathComponent
        return parent == "Applications"
    }

    private var avatarPreview: some View {
        HStack(spacing: 20) {
            ForEach(Self.previewPhases, id: \.self) { phase in
                VStack(spacing: 6) {
                    PixelSpriteView(sprite: phase.sprite, isAnimating: true, style: avatarStyle)
                        .frame(width: 48, height: 48)
                        .background(Theme.notchBackground, in: .rect(cornerRadius: 8))
                        .accessibilityHidden(true)
                    Text(phase.label).font(.caption)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var finishedPreview: some View {
        HStack(spacing: 20) {
            ForEach(FinishedMood.allCases, id: \.self) { mood in
                PixelSpriteView(sprite: mood.sprite, isAnimating: true, style: avatarStyle)
                    .frame(width: 48, height: 48)
                    .background(Theme.notchBackground, in: .rect(cornerRadius: 8))
                    .opacity(mood == finishedMood ? 1 : 0.4)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

@MainActor
enum ConfigFolder {
    static func open() {
        let folder = NotchConfig.fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            showError("Could not create \(folder.path)", error)
            return
        }
        if !NSWorkspace.shared.open(folder) {
            showError("Could not open \(folder.path)", nil)
        }
    }

    private static func showError(_ message: String, _ error: (any Error)?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = error?.localizedDescription ?? "Finder refused to open the folder."
        NSApp.activate()
        alert.runModal()
    }
}
