import AppKit
import NotchCore
import Observation

/// The Simulator tab: which device it shows, that device's apps and settings, and the
/// controls bar. Every command names the shown device, never `booted`, because other sessions
/// and Xcode runs may have their own simulators up.
@MainActor
@Observable
final class SimulatorModel {
    enum Status: Equatable {
        case loading
        case ready
        case noDevice
        case failed(String)
    }

    /// The outcome of the last control, shown under the controls bar.
    struct Notice: Equatable {
        let text: String
        var file: URL?
        var isError = false
    }

    enum Control: Hashable {
        case appearance
        case clock
        case screenshot
        case record
        case link
        case boot
    }

    private(set) var status = Status.loading
    private(set) var devices: [SimDevice] = []
    private(set) var device: SimDevice?
    private(set) var apps: [SimApp] = []
    private(set) var appearance: SimAppearance?
    private(set) var clockOverridden = false
    private(set) var recordingSince: Date?
    private(set) var busy: Set<Control> = []
    var notice: Notice?
    var deepLink = ""
    var isPaused = false
    let mirror = SimulatorMirror()
    @ObservationIgnored private var recording: SimRecording?
    @ObservationIgnored private let simctl: Simctl
    @ObservationIgnored private let saveFolder: URL
    @ObservationIgnored private let isInstalled: Bool
    /// The tab's live dot is kept fresh only once the tab has been opened: users who never use
    /// a simulator pay for no simctl runs.
    @ObservationIgnored private(set) var wasOpened = false

    private static let refreshInterval: Duration = .seconds(3)

    init(
        simctl: Simctl = Simctl(),
        isInstalled: Bool = Simctl.isInstalled(),
        saveFolder: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop", isDirectory: true)
    ) {
        self.simctl = simctl
        self.isInstalled = isInstalled
        self.saveFolder = saveFolder
    }

    var hasBootedDevice: Bool { devices.contains(where: \.isBooted) }
    var isRecording: Bool { recordingSince != nil }

    /// What the mirror task restarts on.
    struct MirrorKey: Equatable {
        let udid: String?
        let isPaused: Bool
    }

    var mirrorKey: MirrorKey { MirrorKey(udid: device?.udid, isPaused: isPaused) }

    func runMirror() async {
        guard let device, !isPaused else { return }
        await mirror.run(device: device, simctl: simctl)
    }

    /// Keeps the device list current while the tab is open: a simulator booted or shut down
    /// elsewhere shows up within a few seconds.
    func watchDevices() async {
        wasOpened = true
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: Self.refreshInterval)
        }
    }

    /// Lists devices only, for the tab's live dot; opening the tab loads the rest.
    @discardableResult
    func refreshDevices() async -> [SimDevice]? {
        guard isInstalled else {
            status = .failed(SimctlError.xcodeMissing.localizedDescription)
            return nil
        }
        do {
            devices = try await simctl.devices()
            return devices
        } catch is CancellationError {
            return nil
        } catch {
            status = .failed(error.localizedDescription)
            return nil
        }
    }

    func refresh() async {
        guard let devices = await refreshDevices() else { return }
        let booted = devices.filter(\.isBooted)
        let chosen = booted.first { $0.udid == device?.udid } ?? booted.first
        guard let chosen else {
            device = nil
            status = .noDevice
            return
        }
        status = .ready
        if chosen.udid != device?.udid { await show(chosen) }
    }

    /// A booted device is shown; a shut one is booted and opened in Simulator first.
    func pick(_ picked: SimDevice) async {
        guard picked.isBooted else {
            await boot(picked)
            return
        }
        await show(picked)
    }

    private func show(_ shown: SimDevice) async {
        device = shown
        apps = []
        appearance = nil
        clockOverridden = false
        isPaused = false
        async let apps = simctl.userApps(shown.udid)
        async let appearance = simctl.appearance(shown.udid)
        async let clock = simctl.hasClockOverride(shown.udid)
        let loaded = ((try? await apps) ?? [], try? await appearance, (try? await clock) ?? false)
        // Another device may have been picked while these ran.
        guard device?.udid == shown.udid else { return }
        (self.apps, self.appearance, clockOverridden) = loaded
    }

    private func boot(_ picked: SimDevice) async {
        await perform(.boot) {
            try await self.simctl.boot(picked.udid)
            Self.openSimulator(showing: picked.udid)
        }
        await refresh()
        if let booted = devices.first(where: { $0.udid == picked.udid && $0.isBooted }) {
            await show(booted)
        }
    }

    /// Simulator.app shows the device in a window, which the live mirror needs.
    private static func openSimulator(showing udid: String) {
        guard
            let app = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: "com.apple.iphonesimulator")
        else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.arguments = ["-CurrentDeviceUDID", udid]
        NSWorkspace.shared.openApplication(at: app, configuration: configuration)
    }

    // MARK: Controls

    func openDeepLink() async {
        let link = deepLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let device, !link.isEmpty else { return }
        await perform(.link) { try await self.simctl.openURL(device.udid, link) }
    }

    func launch(_ app: SimApp) async {
        guard let device else { return }
        await perform(nil) { try await self.simctl.launch(device.udid, bundleID: app.bundleID) }
    }

    func toggleAppearance() async {
        guard let device else { return }
        let next = (appearance ?? .light).toggled
        await perform(.appearance) {
            try await self.simctl.setAppearance(device.udid, next)
            if self.device?.udid == device.udid { self.appearance = next }
        }
    }

    func toggleClock() async {
        guard let device else { return }
        let overridden = clockOverridden
        await perform(.clock) {
            if overridden {
                try await self.simctl.clearStatusBar(device.udid)
            } else {
                try await self.simctl.overrideClock(device.udid)
            }
            if self.device?.udid == device.udid { self.clockOverridden = !overridden }
        }
    }

    func takeScreenshot() async {
        guard let device else { return }
        let file = saveFile(for: device, extension: "png")
        await perform(.screenshot) {
            try await self.simctl.screenshot(device.udid, to: file)
            self.notice = Notice(text: "Saved \(file.lastPathComponent)", file: file)
        }
    }

    /// `shiba sim-shot` saved a screenshot; the tab says so while it shows that device.
    func agentSaved(_ file: URL, of device: SimDevice) {
        guard device.udid == self.device?.udid else { return }
        notice = Notice(text: "An agent saved \(file.lastPathComponent)", file: file)
    }

    func toggleRecording() async {
        if let recording {
            self.recording = nil
            recordingSince = nil
            await perform(.record) {
                let file = try await recording.stop()
                self.notice = Notice(text: "Saved \(file.lastPathComponent)", file: file)
            }
            return
        }
        guard let device else { return }
        do {
            recording = try SimRecording(
                udid: device.udid, file: saveFile(for: device, extension: "mov"))
            recordingSince = .now
            notice = nil
        } catch {
            notice = Notice(text: error.localizedDescription, isError: true)
        }
    }

    func revealNoticeFile() {
        guard let file = notice?.file else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }

    /// Runs a control; a failure becomes the notice, and `control` shows a spinner meanwhile.
    private func perform(_ control: Control?, _ body: () async throws -> Void) async {
        if let control { busy.insert(control) }
        defer { if let control { busy.remove(control) } }
        notice = nil
        do {
            try await body()
        } catch is CancellationError {
            return
        } catch {
            notice = Notice(text: error.localizedDescription, isError: true)
        }
    }

    private static let stampFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return formatter
    }()

    private func saveFile(for device: SimDevice, extension ext: String) -> URL {
        let stamp = Self.stampFormat.string(from: .now)
        return saveFolder.appendingPathComponent("\(device.name) \(stamp).\(ext)")
    }

    /// Stops a recording that is still running, so its movie is finished before quit.
    func finishRecording() async {
        guard let recording else { return }
        self.recording = nil
        recordingSince = nil
        _ = try? await recording.stop()
    }
}
