import Foundation

/// `POST /simulator/screenshot`: `shiba sim-shot` asks the app for a PNG of the device the
/// Simulator tab shows, so an agent sees the same screen as the user.
public struct SimulatorRoute: Sendable {
    /// The device the Simulator tab shows, if any.
    public typealias ShownDevice = @Sendable () async -> String?
    /// Told about each screenshot an agent took, so the tab can say so.
    public typealias Taken = @Sendable (SimDevice, URL) async -> Void

    public static let path = "/simulator/screenshot"

    let simctl: Simctl
    let isInstalled: @Sendable () -> Bool
    let shownDevice: ShownDevice
    let taken: Taken

    public init(
        simctl: Simctl = Simctl(),
        isInstalled: @escaping @Sendable () -> Bool = { Simctl.isInstalled() },
        shownDevice: @escaping ShownDevice,
        taken: @escaping Taken
    ) {
        self.simctl = simctl
        self.isInstalled = isInstalled
        self.shownDevice = shownDevice
        self.taken = taken
    }

    private struct Body: Decodable {
        let path: String
    }

    private struct Reply: Encodable {
        let path: String
        let device: String
        let udid: String
    }

    func handle(body data: Data) async -> HTTPResponse {
        guard let body = try? JSONDecoder().decode(Body.self, from: data) else {
            return .error(400, "send {\"path\": \"/absolute/file.png\"}")
        }
        let file = URL(fileURLWithPath: body.path)
        guard body.path.hasPrefix("/"), file.pathExtension.lowercased() == "png" else {
            return .error(400, "path must be an absolute .png path")
        }
        var isFolder: ObjCBool = false
        let folder = file.deletingLastPathComponent().path
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder),
            isFolder.boolValue
        else {
            return .error(400, "\(folder) is not a folder")
        }
        guard isInstalled() else { return .error(503, SimctlError.xcodeMissing.message) }
        do {
            let device = try await simctl.bootedDevice(preferring: await shownDevice())
            try await simctl.screenshot(device.udid, to: file)
            await taken(device, file)
            let reply = Reply(path: file.path, device: device.name, udid: device.udid)
            return .json(200, try JSONEncoder().encode(reply))
        } catch let error as SimctlError {
            return .error(Self.status(of: error), error.message)
        } catch {
            return .error(500, error.localizedDescription)
        }
    }

    static func status(of error: SimctlError) -> Int {
        switch error {
        case .noBootedDevice: 409
        case .xcodeMissing: 503
        case .noHandler, .failed: 500
        }
    }
}

extension SimctlError {
    var message: String { errorDescription ?? "simctl failed" }
}
