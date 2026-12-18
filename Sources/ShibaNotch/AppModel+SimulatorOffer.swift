import AppKit
import NotchCore

extension AppModel {
    /// Simulator.app keeps its devices booted after it quits; the banner offers to shut them
    /// down. A device an agent boots headlessly never opens the app, so it never prompts alone.
    func watchSimulatorApp() {
        let center = NSWorkspace.shared.notificationCenter
        let quit = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard Self.isSimulatorApp(note) else { return }
            MainActor.assumeIsolated { self?.simulatorAppQuit() }
        }
        let launch = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard Self.isSimulatorApp(note) else { return }
            MainActor.assumeIsolated { self?.dismissSimulatorOffer() }
        }
        simulatorAppObservers = [quit, launch]
    }

    private nonisolated static func isSimulatorApp(_ note: Notification) -> Bool {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        return app?.bundleIdentifier == SimulatorMirror.simulatorBundleID
    }

    /// Waits a moment so devices the app shuts down on its way out are listed as such.
    private func simulatorAppQuit() {
        // Without developer tools, xcrun would show the system's install dialog.
        guard Simctl.isInstalled() else { return }
        simulatorOfferTask?.cancel()
        simulatorOfferTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(1.5))
            } catch {
                return
            }
            guard let devices = try? await Simctl().devices() else { return }
            self?.offerShutdown(of: devices)
        }
    }

    private func offerShutdown(of devices: [SimDevice]) {
        guard !isPanelExpanded(), let offer = SimulatorShutdownOffer(booted: devices, now: Date())
        else { return }
        simulatorOffer = offer
        onNewBanner?()
        expireSimulatorOffer(at: offer.deadline)
    }

    private func expireSimulatorOffer(at deadline: Date) {
        simulatorOfferTask?.cancel()
        simulatorOfferTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
            } catch {
                return
            }
            self?.dismissSimulatorOffer()
        }
    }

    func dismissSimulatorOffer() {
        simulatorOfferTask?.cancel()
        guard simulatorOffer != nil else { return }
        simulatorOffer = nil
        onBannerCleared?()
    }

    func shutDownOfferedSimulators() {
        guard var offer = simulatorOffer, !offer.isShuttingDown else { return }
        simulatorOfferTask?.cancel()
        offer.isShuttingDown = true
        offer.error = nil
        simulatorOffer = offer
        let devices = offer.devices
        Task { [weak self] in
            let failure = await SimulatorShutdownOffer.shutDown(devices, simctl: Simctl())
            self?.finishShutdown(failure: failure)
        }
    }

    private func finishShutdown(failure: String?) {
        guard var offer = simulatorOffer else { return }
        guard let failure else {
            dismissSimulatorOffer()
            return
        }
        offer.isShuttingDown = false
        offer.error = failure
        simulatorOffer = offer
        expireSimulatorOffer(at: Date().addingTimeInterval(SimulatorShutdownOffer.displaySeconds))
    }
}
