import Foundation
import NotchCore
import Sparkle
import os

/// Runs Sparkle and answers it from the notch instead of Sparkle's own windows.
///
/// A found update is dismissed at once and only offered; Update starts a new check that installs
/// what it finds. Holding Sparkle's reply open until the user decides would stop its daily checks.
@MainActor
final class AppUpdater: NSObject {
    private static let log = Logger(subsystem: "dev.shiba.notch", category: "update")
    private static let blockerPoll: Duration = .seconds(1)

    private let currentBlocker: () -> RestartBlocker?
    private let onChange: (AppUpdate, _ byUser: Bool) -> Void
    private var sparkle: SPUUpdater?

    private var state = AppUpdate.idle
    private var isInstallRequested = false
    /// The user clicked Update while Sparkle was still closing its previous check.
    private var installsOnceIdle = false
    private var received: UInt64 = 0
    private var expected: UInt64 = 0
    private var cancelRequest: (() -> Void)?
    private var restart: ((SPUUserUpdateChoice) -> Void)?
    private var waitTask: Task<Void, Never>?

    /// - Returns: nil when Sparkle refuses to run this copy, such as a build without its key.
    init?(
        currentBlocker: @escaping () -> RestartBlocker?,
        onChange: @escaping (AppUpdate, _ byUser: Bool) -> Void
    ) {
        self.currentBlocker = currentBlocker
        self.onChange = onChange
        super.init()
        let sparkle = SPUUpdater(
            hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
        do {
            try sparkle.start()
        } catch {
            Self.log.error("Updates are off: \(error, privacy: .public)")
            return nil
        }
        self.sparkle = sparkle
    }

    var checksAutomatically: Bool {
        get { sparkle?.automaticallyChecksForUpdates ?? false }
        set { sparkle?.automaticallyChecksForUpdates = newValue }
    }

    var lastCheck: Date? { sparkle?.lastUpdateCheckDate }

    func check() {
        guard !state.isBusy else { return }
        sparkle?.checkForUpdates()
    }

    func install() {
        guard let sparkle, !state.isBusy, let version = state.version else { return }
        isInstallRequested = true
        move(to: .downloading(version, percent: nil))
        if sparkle.sessionInProgress {
            installsOnceIdle = true
        } else {
            sparkle.checkForUpdates()
        }
    }

    func cancel() {
        installsOnceIdle = false
        guard let cancelRequest else {
            if sparkle?.sessionInProgress != true { endCycle() }
            return
        }
        cancelRequest()
    }

    func restartNow() {
        guard let restart, let version = state.version else { return }
        waitTask?.cancel()
        self.restart = nil
        move(to: .installing(version))
        restart(.install)
    }

    private func move(to state: AppUpdate, byUser: Bool = true) {
        guard state != self.state else { return }
        self.state = state
        onChange(state, byUser)
    }

    private func restartOnceFree() {
        waitTask = Task { [weak self] in
            while let self, let blocker = self.currentBlocker() {
                guard let version = self.state.version else { return }
                self.move(to: .waiting(version, for: blocker))
                do {
                    try await Task.sleep(for: Self.blockerPoll)
                } catch {
                    return
                }
            }
            self?.restartNow()
        }
    }

    /// A check or download that ended without an outcome, such as a canceled one.
    private func endCycle() {
        isInstallRequested = false
        cancelRequest = nil
        restart = nil
        waitTask?.cancel()
        guard state.isBusy else { return }
        move(to: state.version.map(AppUpdate.available) ?? .idle)
    }

    private static func reason(for error: any Error) -> String {
        var codes: Set<Int> = []
        var current: NSError? = error as NSError
        while let error = current {
            if error.domain == NSURLErrorDomain { return offline }
            if error.domain == SUSparkleErrorDomain { codes.insert(error.code) }
            current = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        if !codes.isDisjoint(with: [
            Int(SUError.signatureError.rawValue), Int(SUError.validationError.rawValue),
        ]) {
            return "Its signature is wrong. Nothing was installed."
        }
        if codes.contains(Int(SUError.downloadError.rawValue)) { return offline }
        return "This version keeps running. Try again later."
    }

    private static let offline = "Check your connection, then try again."
}

extension AppUpdater: SPUUserDriver {
    /// Info.plist answers this with SUEnableAutomaticChecks, so Sparkle never asks.
    func show(
        _ request: SPUUpdatePermissionRequest,
        reply: @escaping (SUUpdatePermissionResponse) -> Void
    ) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        cancelRequest = cancellation
        if !isInstallRequested { move(to: .checking) }
    }

    func showUpdateFound(
        with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        cancelRequest = nil
        let version = appcastItem.displayVersionString
        guard isInstallRequested else {
            // Not through move(to:), which drops a repeat: the next daily check finds the same
            // version again, and has to bring back an offer the user put off.
            self.state = .available(version)
            onChange(self.state, state.userInitiated)
            reply(.dismiss)
            return
        }
        move(to: .downloading(version, percent: nil))
        reply(.install)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(
        _ error: any Error, acknowledgement: @escaping () -> Void
    ) {
        move(to: .upToDate)
        acknowledgement()
    }

    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        Self.log.error("Update failed: \(error, privacy: .public)")
        move(to: .failed(version: state.version, reason: Self.reason(for: error)))
        acknowledgement()
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        cancelRequest = cancellation
        received = 0
        expected = 0
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        expected = expectedContentLength
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        received += length
        guard let version = state.version else { return }
        move(to: .downloading(version, received: received, expected: expected))
    }

    func showDownloadDidStartExtractingUpdate() {
        cancelRequest = nil
        guard let version = state.version else { return }
        move(to: .installing(version))
    }

    func showExtractionReceivedProgress(_ progress: Double) {}

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        restart = reply
        restartOnceFree()
    }

    func showInstallingUpdate(
        withApplicationTerminated applicationTerminated: Bool,
        retryTerminatingApplication: @escaping () -> Void
    ) {}

    func showUpdateInstalledAndRelaunched(
        _ relaunched: Bool, acknowledgement: @escaping () -> Void
    ) {
        acknowledgement()
    }

    func dismissUpdateInstallation() {}
}

extension AppUpdater: SPUUpdaterDelegate {
    func updater(
        _ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
        error: (any Error)?
    ) {
        guard installsOnceIdle else {
            endCycle()
            return
        }
        installsOnceIdle = false
        // Sparkle closes the session only after this returns.
        Task { updater.checkForUpdates() }
    }
}
