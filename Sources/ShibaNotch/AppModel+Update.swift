import Foundation
import NotchCore

extension AppModel {
    /// Only a copy in an Applications folder updates itself: Sparkle cannot replace one on the
    /// disk image, and a `build/` copy belongs to its checkout.
    func startUpdates() {
        guard GeneralSettingsView.isInstalled else { return }
        updater = AppUpdater(
            currentBlocker: { [weak self] in self?.restartBlocker },
            onChange: { [weak self] in self?.updateChanged(to: $0, byUser: $1) })
    }

    private var restartBlocker: RestartBlocker? {
        RestartBlocker(
            hasApprovals: !approvals.isEmpty,
            isChatAnswering: chat.isAnsweringAny,
            isRecording: simulator.isRecording)
    }

    private func updateChanged(to new: AppUpdate, byUser: Bool) {
        updateBanner {
            update = new
            switch new {
            // Found from Settings, where the user is looking; only a daily check needs the notch.
            case .available: isOfferingUpdate = !byUser
            case .failed: isOfferingUpdate = true
            default: isOfferingUpdate = false
            }
        }
        updateOfferTask?.cancel()
        guard isOfferingUpdate else { return }
        updateOfferTask = Task { [weak self] in
            var shown = 0
            // Counts only what the user could see: another banner may be covering the offer.
            while shown < AppUpdate.offerSeconds {
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
                if case .update? = self?.banner { shown += 1 }
            }
            self?.dismissUpdateOffer()
        }
    }

    func dismissUpdateOffer() {
        updateOfferTask?.cancel()
        updateBanner { isOfferingUpdate = false }
    }

    func installUpdate() { updater?.install() }

    func cancelUpdate() { updater?.cancel() }

    func restartForUpdate() { updater?.restartNow() }

    /// Opens the notch for an update banner that appears, and closes it for one that goes. A
    /// banner that outranks the update keeps its place either way.
    private func updateBanner(_ change: () -> Void) {
        let before = banner
        change()
        switch (before, banner) {
        case (nil, .update?): onNewBanner?()
        case (.update?, nil): onBannerCleared?()
        default: break
        }
    }
}
