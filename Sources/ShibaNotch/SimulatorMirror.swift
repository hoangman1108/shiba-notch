import AppKit
import CoreImage
import ImageIO
import NotchCore
import Observation
import ScreenCaptureKit
import os

/// The picture in the Simulator tab. With Screen Recording allowed it streams the Simulator
/// window, cropped to the device screen; while that window is off screen (hidden, another
/// Space) the stream stalls, so single captures fill in. Without the grant, or with no window
/// for the device, it falls back to `simctl io screenshot` every 2 s.
@MainActor
@Observable
final class SimulatorMirror {
    enum Mode: Equatable {
        case live
        case slow(SlowReason)
    }

    enum SlowReason: Equatable {
        case noPermission
        case noWindow
    }

    private(set) var frame: CGImage?
    private(set) var mode: Mode?
    /// Native pixels of the device screen, from the last `simctl` screenshot.
    private(set) var screenSize: CGSize?
    private(set) var error: String?
    @ObservationIgnored private var lastStreamFrame = ContinuousClock.now
    @ObservationIgnored private var showing: String?
    /// Screen rects found so far, by device and window size.
    @ObservationIgnored private var crops: [String: CGRect] = [:]

    nonisolated static let simulatorBundleID = "com.apple.iphonesimulator"
    private static let slowInterval: Duration = .seconds(2)
    private static let stallAfter: Duration = .seconds(1)
    private static let captureInterval: Duration = .milliseconds(100)
    private static let windowCheckInterval: Duration = .seconds(2)
    private static let cropAttempts = 5
    nonisolated private static let log = Logger(subsystem: "dev.shiba.notch", category: "mirror")

    #if DEBUG
    /// A shot run's frame, which `run` leaves in place.
    @ObservationIgnored private var isStaged = false
    /// New pictures put on screen, for `scripts/perf-probe-sim.sh`.
    @ObservationIgnored private(set) var shownFrames = 0

    func stage(frame: CGImage, screenSize: CGSize) {
        self.frame = frame
        self.screenSize = screenSize
        mode = .live
        isStaged = true
    }
    #endif

    /// Mirrors `device` until the task is cancelled (tab hidden, paused, device changed).
    /// The last frame stays up after a pause.
    func run(device: SimDevice, simctl: Simctl) async {
        #if DEBUG
        if isStaged { return }
        #endif
        if showing != device.udid {
            frame = nil
            screenSize = nil
            error = nil
            showing = device.udid
        }
        while !Task.isCancelled {
            guard CGPreflightScreenCaptureAccess() else {
                await slowTick(device, simctl, reason: .noPermission)
                continue
            }
            guard let window = await Self.window(for: device) else {
                await slowTick(device, simctl, reason: .noWindow)
                continue
            }
            guard !Task.isCancelled else { return }
            await live(window, device: device, simctl: simctl)
        }
    }

    func requestPermission() {
        if !CGRequestScreenCaptureAccess(),
            let settings = URL(
                string: "x-apple.systempreferences:com.apple.preference.security"
                    + "?Privacy_ScreenCapture")
        {
            NSWorkspace.shared.open(settings)
        }
    }

    private func countShown() {
        #if DEBUG
        shownFrames += 1
        #endif
    }

    // MARK: Slow path

    private func slowTick(_ device: SimDevice, _ simctl: Simctl, reason: SlowReason) async {
        mode = .slow(reason)
        if let image = await screenshot(device, simctl, type: "jpeg") {
            frame = Self.mirrorSized(image) ?? image
            countShown()
        }
        try? await Task.sleep(for: Self.slowInterval)
    }

    private func screenshot(_ device: SimDevice, _ simctl: Simctl, type: String) async -> CGImage? {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("shiba-sim-\(UUID().uuidString).\(type)")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            try await simctl.screenshot(device.udid, to: file, type: type)
        } catch is CancellationError {
            return nil
        } catch {
            self.error = error.localizedDescription
            return nil
        }
        error = nil
        // Read before the deferred delete: an image source decodes lazily from its file.
        guard let data = try? Data(contentsOf: file),
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        screenSize = CGSize(width: image.width, height: image.height)
        return image
    }

    /// At the size the mirror draws (2x its width), as stream frames are, rather than holding
    /// a native-size screenshot.
    private static func mirrorSized(_ image: CGImage) -> CGImage? {
        let width = Int(SimulatorMirrorView.width * 2)
        let height = Int((Double(width) * Double(image.height) / Double(image.width)).rounded())
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    // MARK: Live path

    private static func window(for device: SimDevice) async -> SCWindow? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: false)
            let matches = content.windows.filter {
                $0.owningApplication?.bundleIdentifier == simulatorBundleID
                    && $0.title == device.name && $0.frame.height > 100
            }
            // Titles carry no iOS version: two devices of one name cannot be told apart.
            return matches.count == 1 ? matches.first : nil
        } catch {
            log.error("listing windows failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Streams `window` until it closes or changes size, or the task is cancelled.
    private func live(_ window: SCWindow, device: SimDevice, simctl: Simctl) async {
        let crop = await screenRect(in: window, device: device, simctl: simctl)
        let configuration = Self.configuration(crop: crop)
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let sink = StreamSink { [weak self] image in
            Task { @MainActor in self?.deliver(image) }
        }
        error = nil
        let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        do {
            try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: sink.queue)
            try await stream.startCapture()
        } catch {
            // A grant revoked since the preflight lands here; stills keep the mirror moving.
            Self.log.error("stream failed: \(error.localizedDescription, privacy: .public)")
            await slowTick(device, simctl, reason: .noPermission)
            return
        }
        mode = .live
        lastStreamFrame = .now
        await watch(window, filter: filter, configuration: configuration)
        try? await stream.stopCapture()
    }

    /// `nil` is an idle frame: the stream is alive and the screen has not changed.
    private func deliver(_ image: CGImage?) {
        lastStreamFrame = .now
        if let image {
            frame = image
            countShown()
        }
    }

    /// Fills in with single captures while the stream stalls, and returns once the window is
    /// gone or resized, so the caller measures the crop again.
    private func watch(
        _ window: SCWindow, filter: SCContentFilter, configuration: SCStreamConfiguration
    ) async {
        var lastCheck = ContinuousClock.now
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.captureInterval)
            guard !Task.isCancelled else { return }
            if ContinuousClock.now - lastStreamFrame > Self.stallAfter,
                let image = try? await SCScreenshotManager.captureImage(
                    contentFilter: filter, configuration: configuration)
            {
                frame = image
                countShown()
            }
            guard ContinuousClock.now - lastCheck > Self.windowCheckInterval else { continue }
            lastCheck = .now
            let current = await Self.window(byID: window.windowID)
            if current?.frame.size != window.frame.size { return }
        }
    }

    private static func window(byID id: CGWindowID) async -> SCWindow? {
        let content = try? await SCShareableContent.excludingDesktopWindows(
            false, onScreenWindowsOnly: false)
        return content?.windows.first { $0.windowID == id }
    }

    /// The device screen inside the window, in window points: a native screenshot matched
    /// against a capture of the window, kept per device and window size. The whole window
    /// when the screen never holds still long enough to match.
    private func screenRect(in window: SCWindow, device: SimDevice, simctl: Simctl) async
        -> CGRect
    {
        let whole = CGRect(origin: .zero, size: window.frame.size)
        let key = "\(device.udid) \(Int(whole.width))x\(Int(whole.height))"
        if let known = crops[key] { return known }
        for _ in 0..<Self.cropAttempts where !Task.isCancelled {
            if let found = await matchScreen(in: window, device: device, simctl: simctl) {
                crops[key] = found
                return found
            }
            try? await Task.sleep(for: .seconds(1))
        }
        return whole
    }

    /// The screenshot takes about a second; a screen that changed meanwhile cannot be matched,
    /// so the window is captured before and after and must look the same both times.
    private func matchScreen(in window: SCWindow, device: SimDevice, simctl: Simctl) async
        -> CGRect?
    {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let points = SCStreamConfiguration()
        points.width = Int(window.frame.width)
        points.height = Int(window.frame.height)
        points.showsCursor = false
        guard
            let before = try? await SCScreenshotManager.captureImage(
                contentFilter: filter, configuration: points),
            let native = await screenshot(device, simctl, type: "png"),
            let after = try? await SCScreenshotManager.captureImage(
                contentFilter: filter, configuration: points)
        else { return nil }
        let thumbnailHeight = Int((60 * Double(native.height) / Double(native.width)).rounded())
        return await Task.detached(priority: .userInitiated) {
            guard
                let screen = GrayImage(native, width: 60, height: thumbnailHeight),
                let first = GrayImage(before, width: before.width, height: before.height),
                let last = GrayImage(after, width: after.width, height: after.height),
                ScreenLocator.isStill(first, last)
            else { return CGRect?.none }
            return ScreenLocator.locate(screen: screen, in: last)
        }.value
    }

    private static func configuration(crop: CGRect) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = crop
        configuration.width = Int(crop.width * 2)
        configuration.height = Int(crop.height * 2)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.showsCursor = false
        configuration.queueDepth = 3
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        return configuration
    }
}

/// Turns complete stream frames into images off the main actor. Idle frames (an unchanged
/// screen) arrive as `nil`, so a still screen is not taken for a stalled stream.
private final class StreamSink: NSObject, SCStreamOutput, Sendable {
    let queue = DispatchQueue(label: "dev.shiba.notch.mirror", qos: .userInteractive)
    private let context = CIContext()
    private let onFrame: @Sendable (CGImage?) -> Void

    init(onFrame: @escaping @Sendable (CGImage?) -> Void) {
        self.onFrame = onFrame
    }

    func stream(
        _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen else { return }
        switch Self.status(of: sampleBuffer) {
        case .idle:
            onFrame(nil)
        case .complete:
            guard let pixels = sampleBuffer.imageBuffer else { return }
            let image = CIImage(cvPixelBuffer: pixels)
            guard let picture = context.createCGImage(image, from: image.extent) else { return }
            onFrame(picture)
        default:
            return
        }
    }

    private static func status(of sampleBuffer: CMSampleBuffer) -> SCFrameStatus? {
        guard
            let attachments = CMSampleBufferGetSampleAttachmentsArray(
                sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
            let raw = attachments.first?[.status] as? Int
        else { return nil }
        return SCFrameStatus(rawValue: raw)
    }
}
