import Foundation
import NotchCore

extension AppModel {
    /// Called once the notch panel is up, so the banner has somewhere to show.
    func welcomeOnFirstOpen() {
        let defaults = UserDefaults.standard
        agentHooks.refresh()
        codexHooks.refresh()
        let isConnected = [agentHooks, codexHooks].contains { $0.status?.hasOurHooks == true }
        guard let welcome = Welcome(
            isInstalled: SettingsView.isInstalled,
            alreadyShown: defaults.bool(forKey: Welcome.shownKey),
            isConnected: isConnected) else { return }
        defaults.set(true, forKey: Welcome.shownKey)
        self.welcome = welcome
        onNewBanner?()
        ConfettiWindow.fire()
        welcomeTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(Welcome.displaySeconds))
            } catch {
                return
            }
            self?.dismissWelcome()
        }
    }

    func dismissWelcome() {
        welcomeTask?.cancel()
        guard welcome != nil else { return }
        welcome = nil
        onBannerCleared?()
    }

    func connectFromWelcome() {
        dismissWelcome()
        openSettings(tab: .agents)
    }
}
