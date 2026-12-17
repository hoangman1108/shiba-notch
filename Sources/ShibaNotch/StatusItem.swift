import AppKit
import NotchCore

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let model: AppModel
    private let panel: NotchPanelController
    private let toggleItem = NSMenuItem(title: "Hide notch", action: nil, keyEquivalent: "")
    private let dotsItem = NSMenuItem(title: "Dot avatars", action: nil, keyEquivalent: "")

    init(model: AppModel, panel: NotchPanelController) {
        self.model = model
        self.panel = panel
        super.init()
        statusItem.button?.image = NSImage(
            systemSymbolName: "pawprint.fill",
            accessibilityDescription: "ShibaNotch"
        )
        statusItem.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        toggleItem.action = #selector(toggleNotch)
        toggleItem.target = self
        menu.addItem(toggleItem)
        dotsItem.action = #selector(toggleDots)
        dotsItem.target = self
        menu.addItem(dotsItem)
        menu.addItem(item("Reload config", #selector(reloadConfig)))
        menu.addItem(item("Open config folder", #selector(openConfigFolder)))
        menu.addItem(.separator())
        menu.addItem(item("Quit ShibaNotch", #selector(quit), key: "q"))
        return menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        toggleItem.title = panel.isShown ? "Hide notch" : "Show notch"
        dotsItem.state = avatarStyle == .dots ? .on : .off
    }

    private var avatarStyle: AvatarStyle {
        UserDefaults.standard.string(forKey: AvatarStyle.defaultsKey)
            .flatMap(AvatarStyle.init(rawValue:)) ?? .pixel
    }

    @objc private func toggleDots() {
        let next: AvatarStyle = avatarStyle == .dots ? .pixel : .dots
        UserDefaults.standard.set(next.rawValue, forKey: AvatarStyle.defaultsKey)
    }

    @objc private func toggleNotch() {
        panel.setShown(!panel.isShown)
    }

    @objc private func reloadConfig() {
        model.reloadConfig()
    }

    @objc private func openConfigFolder() {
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

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func showError(_ message: String, _ error: (any Error)?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = error?.localizedDescription ?? "Finder refused to open the folder."
        NSApp.activate()
        alert.runModal()
    }
}
