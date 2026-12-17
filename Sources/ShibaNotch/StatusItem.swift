import AppKit
import NotchCore

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel: NotchPanelController
    private let settings: SettingsWindowController
    private let toggleItem = NSMenuItem(title: "Hide notch", action: nil, keyEquivalent: "")

    init(model: AppModel, panel: NotchPanelController) {
        self.panel = panel
        settings = SettingsWindowController(model: model)
        super.init()
        model.onOpenSettings = { [weak self] tab in self?.settings.show(tab: tab) }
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
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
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
    }

    @objc private func toggleNotch() {
        panel.setShown(!panel.isShown)
    }

    @objc private func openSettings() {
        settings.show()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
