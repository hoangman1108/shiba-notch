import Foundation

public struct SimDevice: Equatable, Sendable, Identifiable {
    public let udid: String
    public let name: String
    /// "iOS 26.5", from the runtime key the device is listed under.
    public let runtime: String
    public let isBooted: Bool

    public var id: String { udid }

    public init(udid: String, name: String, runtime: String, isBooted: Bool) {
        self.udid = udid
        self.name = name
        self.runtime = runtime
        self.isBooted = isBooted
    }
}

public struct SimApp: Equatable, Sendable, Identifiable {
    public let bundleID: String
    public let name: String

    public var id: String { bundleID }

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

public enum SimAppearance: String, Sendable {
    case light
    case dark

    public var toggled: SimAppearance { self == .light ? .dark : .light }
}

public enum SimctlError: LocalizedError, Equatable {
    /// xcrun is absent, or present without Xcode (Command Line Tools have no simctl).
    case xcodeMissing
    case noBootedDevice
    /// `openurl` for a scheme no installed app claims.
    case noHandler(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .xcodeMissing: "simctl needs Xcode. Install it, then run xcode-select -s."
        case .noBootedDevice: "No simulator is running."
        case let .noHandler(url): "No app handles \(SimctlParser.scheme(of: url))"
        case let .failed(message): message
        }
    }
}

/// Reads `simctl` output. `list -j` is JSON; `listapps` prints an old-style plist.
public enum SimctlParser {
    private struct DeviceList: Decodable {
        struct Device: Decodable {
            let udid: String
            let name: String
            let state: String
            let isAvailable: Bool?
        }

        let devices: [String: [Device]]
    }

    /// Available iOS devices, booted first, then by runtime (newest first) and name.
    public static func devices(_ data: Data) throws -> [SimDevice] {
        let list = try JSONDecoder().decode(DeviceList.self, from: data)
        var devices: [SimDevice] = []
        for (key, entries) in list.devices {
            guard let runtime = runtimeName(key), runtime.hasPrefix("iOS") else { continue }
            for entry in entries where entry.isAvailable != false {
                devices.append(SimDevice(
                    udid: entry.udid, name: entry.name, runtime: runtime,
                    isBooted: entry.state == "Booted"))
            }
        }
        return devices.sorted { lhs, rhs in
            if lhs.isBooted != rhs.isBooted { return lhs.isBooted }
            if lhs.runtime != rhs.runtime {
                return lhs.runtime.compare(rhs.runtime, options: .numeric) == .orderedDescending
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// `com.apple.CoreSimulator.SimRuntime.iOS-26-5` → `iOS 26.5`.
    public static func runtimeName(_ key: String) -> String? {
        guard let last = key.split(separator: ".").last else { return nil }
        let parts = last.split(separator: "-")
        guard parts.count >= 2 else { return nil }
        return "\(parts[0]) " + parts.dropFirst().joined(separator: ".")
    }

    /// Apps the user installed, by name; the system apps are left out.
    public static func userApps(_ data: Data) throws -> [SimApp] {
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        guard let apps = plist as? [String: [String: Any]] else {
            throw SimctlError.failed("simctl listapps printed something that is not an app list")
        }
        return apps.compactMap { bundleID, info in
            guard info["ApplicationType"] as? String == "User" else { return nil }
            let name =
                (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String)
                ?? bundleID
            return SimApp(bundleID: bundleID, name: name)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// `simctl ui <udid> appearance` prints `light`, `dark`, or `unknown` for a shut device.
    public static func appearance(_ data: Data) -> SimAppearance? {
        SimAppearance(rawValue: String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// `status_bar <udid> list` names each override under a header; the clock is `Time:`.
    public static func hasClockOverride(_ data: Data) -> Bool {
        String(decoding: data, as: UTF8.self).split(separator: "\n")
            .contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("Time:") }
    }

    static func scheme(of url: String) -> String {
        guard let colon = url.firstIndex(of: ":") else { return url }
        return String(url[...colon]) + "//"
    }
}

/// `xcrun simctl` behind a `CommandRunner`, so tests can answer for it. Every call names its
/// device: other sessions and Xcode runs may share the machine's simulators.
public struct Simctl: Sendable {
    public static let xcrun = "/usr/bin/xcrun"
    /// `xcrun` exits 72 when it cannot find a developer tool.
    static let toolMissingCode: Int32 = 72
    /// `LSApplicationWorkspaceErrorDomain` 115: no app claims the URL's scheme.
    static let noHandlerCode: Int32 = 115

    /// Where `xcode-select -s` points; unset, xcrun uses Xcode in /Applications.
    public static let selectedDeveloperDirectory = "/var/db/xcode_select_link"
    static let defaultDeveloperDirectory = "/Applications/Xcode.app/Contents/Developer"

    private let runner: any CommandRunner

    public init(runner: any CommandRunner = ProcessRunner()) {
        self.runner = runner
    }

    /// Whether Xcode's simctl is there, checked without running xcrun: on a Mac without
    /// developer tools, /usr/bin/xcrun offers to install them in a system dialog.
    public static func isInstalled(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        selectedLink: String = selectedDeveloperDirectory
    ) -> Bool {
        let developer =
            environment["DEVELOPER_DIR"]
            ?? (try? FileManager.default.destinationOfSymbolicLink(atPath: selectedLink))
            ?? defaultDeveloperDirectory
        return FileManager.default.isExecutableFile(atPath: developer + "/usr/bin/simctl")
    }

    public func devices() async throws -> [SimDevice] {
        try SimctlParser.devices(await simctl(["list", "devices", "-j"]))
    }

    /// The device to show: `preferred` while it is still booted, else the first booted one.
    public func bootedDevice(preferring preferred: String?) async throws -> SimDevice {
        let booted = try await devices().filter(\.isBooted)
        if let match = booted.first(where: { $0.udid == preferred }) { return match }
        guard let first = booted.first else { throw SimctlError.noBootedDevice }
        return first
    }

    public func boot(_ udid: String) async throws {
        _ = try await simctl(["boot", udid])
    }

    public func shutdown(_ udid: String) async throws {
        _ = try await simctl(["shutdown", udid])
    }

    public func userApps(_ udid: String) async throws -> [SimApp] {
        try SimctlParser.userApps(await simctl(["listapps", udid]))
    }

    public func launch(_ udid: String, bundleID: String) async throws {
        _ = try await simctl(["launch", udid, bundleID])
    }

    public func openURL(_ udid: String, _ url: String) async throws {
        do {
            _ = try await runner.run(Self.xcrun, ["simctl", "openurl", udid, url])
        } catch let ProcessRunnerError.nonZeroExit(_, code, _, _) where code == Self.noHandlerCode {
            throw SimctlError.noHandler(url)
        } catch let error as ProcessRunnerError {
            throw Self.mapped(error)
        }
    }

    public func appearance(_ udid: String) async throws -> SimAppearance? {
        SimctlParser.appearance(try await simctl(["ui", udid, "appearance"]))
    }

    public func setAppearance(_ udid: String, _ appearance: SimAppearance) async throws {
        _ = try await simctl(["ui", udid, "appearance", appearance.rawValue])
    }

    public func hasClockOverride(_ udid: String) async throws -> Bool {
        SimctlParser.hasClockOverride(try await simctl(["status_bar", udid, "list"]))
    }

    /// The marketing look: 9:41, full battery charging, full bars.
    public func overrideClock(_ udid: String) async throws {
        _ = try await simctl([
            "status_bar", udid, "override", "--time", "9:41", "--batteryState", "charged",
            "--batteryLevel", "100", "--cellularBars", "4", "--wifiBars", "3",
        ])
    }

    public func clearStatusBar(_ udid: String) async throws {
        _ = try await simctl(["status_bar", udid, "clear"])
    }

    /// The screen at native resolution, no bezel. Needs no Screen Recording grant.
    public func screenshot(_ udid: String, to file: URL, type: String = "png") async throws {
        _ = try await simctl(["io", udid, "screenshot", "--type=\(type)", file.path])
    }

    private func simctl(_ arguments: [String]) async throws -> Data {
        do {
            return try await runner.run(Self.xcrun, ["simctl"] + arguments)
        } catch let error as ProcessRunnerError {
            throw Self.mapped(error)
        }
    }

    static func mapped(_ error: ProcessRunnerError) -> SimctlError {
        switch error {
        case .launchFailed:
            return .xcodeMissing
        case let .nonZeroExit(_, code, stderr, _):
            if code == toolMissingCode { return .xcodeMissing }
            return .failed(lastLine(of: stderr))
        case .timedOut:
            return .failed(error.localizedDescription)
        }
    }

    /// simctl's last stderr line is its most specific ("Simulator device failed to open …"
    /// comes before the underlying error), so prefer the line that names what failed.
    private static func lastLine(of stderr: String) -> String {
        let lines = stderr.split(separator: "\n").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        return lines.first { $0.hasPrefix("Simulator device failed") || $0.hasPrefix("Invalid") }
            ?? lines.last ?? "simctl failed with no message"
    }
}
