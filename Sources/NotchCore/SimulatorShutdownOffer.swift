import Foundation

/// Simulators still booted after Simulator.app quit, offered for shutdown from the banner.
/// Quitting the app leaves its devices running in the background; an agent's headless device
/// is booted the same way, so the banner names each device and shuts down only those.
public struct SimulatorShutdownOffer: Equatable, Sendable {
    public static let displaySeconds: TimeInterval = 20

    public let devices: [SimDevice]
    public let deadline: Date
    public var isShuttingDown = false
    public var error: String?

    /// nil when nothing is booted, so there is nothing to offer.
    public init?(booted devices: [SimDevice], now: Date) {
        let booted = devices.filter(\.isBooted)
        guard !booted.isEmpty else { return nil }
        self.devices = booted
        deadline = now.addingTimeInterval(Self.displaySeconds)
    }

    public var title: String {
        devices.count == 1
            ? "\(devices[0].name) is still running"
            : "\(devices.count) simulators are still running"
    }

    public var detail: String {
        error ?? (devices.count == 1
            ? "Simulator quit, but the device stays booted."
            : devices.map(\.name).joined(separator: ", "))
    }

    /// Shuts down the offered devices one by one, then reads the list again: a device that
    /// went down another way is fine, one still booted is the error.
    /// - Returns: nil when none of them is still booted, else what to show in the banner.
    public static func shutDown(_ devices: [SimDevice], simctl: Simctl) async -> String? {
        var failure: String?
        for device in devices {
            do {
                try await simctl.shutdown(device.udid)
            } catch {
                failure = failure ?? error.localizedDescription
            }
        }
        guard let failure else { return nil }
        let offered = Set(devices.map(\.udid))
        guard let listed = try? await simctl.devices() else { return failure }
        let stillBooted = listed.contains { $0.isBooted && offered.contains($0.udid) }
        return stillBooted ? failure : nil
    }
}
