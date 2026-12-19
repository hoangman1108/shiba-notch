import AppKit
import NotchCore
import SwiftUI

/// One reusable Settings window. The app is an accessory with no Dock icon, so showing it must
/// also activate the app, or the window opens behind whatever is in front.
@MainActor
final class SettingsWindowController {
    private let model: AppModel
    private let selection = SettingsSelection()
    private var window: NSWindow?
    private var observers: [any NSObjectProtocol] = []

    init(model: AppModel) {
        self.model = model
    }

    func show(tab: SettingsTab = .general) {
        selection.tab = tab
        let window = window ?? makeWindow()
        self.window = window
        fit(window)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(
            rootView: SettingsView(model: model, selection: selection)
        ))
        window.title = "ShibaNotch Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        observe(NSWindow.didResizeNotification, from: window) { $0.fit(window) }
        // Only the cap: a shorter one resizes the window, which then fits it.
        observe(NSWindow.didChangeScreenNotification, from: window) { $0.capHeight(of: window) }
        observe(NSApplication.didChangeScreenParametersNotification, from: nil) {
            $0.capHeight(of: window)
        }
        return window
    }

    private func observe(
        _ name: Notification.Name, from object: NSWindow?,
        _ action: @escaping @MainActor (SettingsWindowController) -> Void
    ) {
        observers.append(NotificationCenter.default.addObserver(
            forName: name, object: object, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                action(self)
            }
        })
    }

    /// Past this the settings scroll, so the window stays a panel rather than a full-height sheet.
    private static let contentHeightLimit: CGFloat = 640

    private func capHeight(of window: NSWindow) {
        guard let visible = (window.screen ?? .main)?.visibleFrame else { return }
        let titleBar = window.frame.height - window.contentLayoutRect.height
        selection.maxHeight = min(visible.height - titleBar, Self.contentHeightLimit)
    }

    /// Caps the content at the screen's height, and moves a window that grew past the screen's
    /// edge back onto it.
    private func fit(_ window: NSWindow) {
        capHeight(of: window)
        guard let visible = (window.screen ?? .main)?.visibleFrame else { return }
        let top = min(window.frame.maxY, visible.maxY)
        let originY = max(top - window.frame.height, visible.minY)
        if originY != window.frame.minY {
            window.setFrameOrigin(NSPoint(x: window.frame.minX, y: originY))
        }
    }
}

enum SettingsTab: Hashable {
    case general
    case agents
    case whatsNew
}

@MainActor
@Observable
final class SettingsSelection {
    var tab: SettingsTab = .general
    var maxHeight = CGFloat.infinity
}

/// As tall as its content up to `maxHeight`. Past that the content gets less height than it
/// asked for, which is what makes a Form scroll; `fixedSize` never lets that happen.
private struct CappedHeight: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let ideal = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: ideal.width, height: min(ideal.height, maxHeight))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

struct SettingsView: View {
    let model: AppModel
    @Bindable var selection: SettingsSelection
    @AppStorage(MenuBarIcon.defaultsKey) private var menuBarIcon: MenuBarIcon = .shiba
    @AppStorage(AvatarStyle.defaultsKey) private var avatarStyle: AvatarStyle = .pixel
    @AppStorage(FinishedMood.defaultsKey) private var finishedMood: FinishedMood = .dark
    @AppStorage(HeaderDrink.beerFromKey) private var beerFrom = HeaderDrink.defaultBeerFrom
    @AppStorage(HeaderDrink.beerUntilKey) private var beerUntil = HeaderDrink.defaultBeerUntil
    @State private var loginItem = LoginItem()
    @Environment(\.appearsActive) private var appearsActive

    private static let previewPhases: [AgentPhase] = [
        .idle, .working, .waitingForApproval, .needsInput,
    ]

    var body: some View {
        CappedHeight(maxHeight: selection.maxHeight) { content }
            .frame(width: 480)
    }

    private var content: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $selection.tab) {
                Text("General").tag(SettingsTab.general)
                Text("Agents").tag(SettingsTab.agents)
                Text("What's new").tag(SettingsTab.whatsNew)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.top, 12)
            switch selection.tab {
            case .general: general
            case .agents: AgentsSettingsView(claude: model.agentHooks, codex: model.codexHooks)
            case .whatsNew: WhatsNewSettingsView()
            }
        }
    }

    private var general: some View {
        Form {
            loginSection
            Section("Menu bar") {
                Picker("Icon", selection: $menuBarIcon) {
                    ForEach(MenuBarIcon.allCases, id: \.self) { icon in
                        Image(nsImage: icon.image)
                            .accessibilityLabel(icon.label)
                            .tag(icon)
                    }
                }
                .pickerStyle(.segmented)
            }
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
            Section("Header drink") {
                hourPicker("Beer from", selection: $beerFrom)
                hourPicker("Matcha from", selection: $beerUntil)
                Text(beerFrom == beerUntil
                    ? "Matcha all day."
                    : "Beer from \(Self.hourLabel(beerFrom)) until \(Self.hourLabel(beerUntil)), "
                        + "matcha the rest of the day.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Completion alerts") {
                Toggle("Show a banner when a turn of 20 s or more finishes", isOn: Binding(
                    get: { model.alertsEnabled },
                    set: { model.setAlertsEnabled($0) }
                ))
            }
            Section("Shelf") {
                Picker("Clear unpinned shelves", selection: Binding(
                    get: { model.shelfLifetime },
                    set: { model.shelfLifetime = $0 }
                )) {
                    ForEach(ShelfLifetime.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Remove empty shelves", selection: Binding(
                    get: { model.removesEmptyShelves },
                    set: { model.removesEmptyShelves = $0 }
                )) {
                    Text("After 24 hours").tag(true)
                    Text("Only when I delete them").tag(false)
                }
                Text("The time starts again when files are added or a shelf is unpinned. "
                    + "Pinned shelves are never cleared, and clearing never touches your files.")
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
                .background(ThinScroller())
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

    static var isInstalled: Bool {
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

    private func hourPicker(_ title: String, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(0..<24, id: \.self) { hour in
                Text(Self.hourLabel(hour)).tag(hour)
            }
        }
    }

    /// "4 PM" or "16:00", following the user's clock setting.
    private static func hourLabel(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now)
        return date?.formatted(date: .omitted, time: .shortened) ?? "\(hour):00"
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

/// Put behind a row, gives the scroll view around it the thin overlay scroller even when System
/// Settings always shows scroll bars, which are wide.
struct ThinScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ScrollerStyler() }

    func updateNSView(_ view: NSView, context: Context) {}

    private final class ScrollerStyler: NSView {
        private var styleObservation: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // AppKit puts the system's style back when that setting changes.
            styleObservation = enclosingScrollView?.observe(
                \.scrollerStyle, options: .initial
            ) { scrollView, _ in
                MainActor.assumeIsolated {
                    guard scrollView.scrollerStyle != .overlay else { return }
                    scrollView.scrollerStyle = .overlay
                }
            }
            enclosingScrollView?.verticalScroller?.controlSize = .small
        }
    }
}

@MainActor
enum ConfigFolder {
    static func open(_ folder: URL = NotchConfig.fileURL.deletingLastPathComponent()) {
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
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
