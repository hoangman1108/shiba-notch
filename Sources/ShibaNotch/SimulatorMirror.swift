import AppKit
import ImageIO
import NotchCore
import Observation
import ScreenCaptureKit
import Synchronization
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

    /// The still picture shown: a staged frame, a `simctl` screenshot or a stall capture.
    private(set) var frame: CGImage?
    /// Pixels of the streamed frame in `liveLayer`; set while it, not `frame`, is shown.
    private(set) var liveSize: CGSize?
    @ObservationIgnored let liveLayer = SimulatorMirror.makeLiveLayer()
    /// Puts the stream's frames on `liveLayer` from its own queue.
    @ObservationIgnored private var sink: StreamSink?
    private(set) var mode: Mode?
    /// Native pixels of the device screen, from the last `simctl` screenshot.
    private(set) var screenSize: CGSize?
    private(set) var error: String?
    @ObservationIgnored private var showing: String?
    /// Screen rects found so far, by device and window size.
    @ObservationIgnored private var crops: [String: CGRect] = [:]

    nonisolated static let simulatorBundleID = "com.apple.iphonesimulator"
    private static let slowInterval: Duration = .seconds(2)
    private static let stallAfter: Duration = .seconds(1)
    /// A window off screen suspends the stream; one still a second keeps the mirror current.
    private static let stillInterval: Duration = .seconds(1)
    private static let captureInterval: Duration = .milliseconds(100)
    private static let windowCheckInterval: Duration = .seconds(2)
    private static let cropAttempts = 5
    nonisolated private static let log = Logger(subsystem: "dev.shiba.notch", category: "mirror")

    #if DEBUG
    /// A shot run's frame, which `run` leaves in place.
    @ObservationIgnored private var isStaged = false
    @ObservationIgnored private var shownStills = 0
    @ObservationIgnored private var shownByPastSinks = 0
    /// New pictures put on screen, for `scripts/perf-probe-sim.sh`.
    var shownFrames: Int { shownStills + shownByPastSinks + (sink?.shownFrames ?? 0) }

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
            dropLive()
            replaceSink(with: nil)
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

    private func show(_ image: CGImage) {
        frame = image
        dropLive()
        #if DEBUG
        shownStills += 1
        #endif
    }

    private func dropLive() {
        if liveSize != nil { liveSize = nil }
        sink?.drop()
    }

    /// A replaced sink's stream may still deliver until `stopCapture` returns; retiring it
    /// keeps those frames off the shared layer.
    private func replaceSink(with next: StreamSink?) {
        #if DEBUG
        shownByPastSinks += sink?.shownFrames ?? 0
        #endif
        sink?.retire()
        sink = next
    }

    // MARK: Slow path

    private func slowTick(_ device: SimDevice, _ simctl: Simctl, reason: SlowReason) async {
        mode = .slow(reason)
        if let image = await screenshot(device, simctl, type: "jpeg") {
            show(Self.mirrorSized(image) ?? image)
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
        // A cancelled run must not replace the sink of the run that superseded it.
        guard !Task.isCancelled else { return }
        let configuration = Self.configuration(crop: crop)
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let sink = StreamSink(layer: liveLayer) { [weak self] sink, size, generation in
            Task { @MainActor in self?.adopt(size, from: sink, generation: generation) }
        }
        replaceSink(with: sink)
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
        await watch(window, sink: sink, filter: filter, configuration: configuration)
        try? await stream.stopCapture()
    }

    /// SwiftUI hears of the stream's first frame and of size changes only; an announcement
    /// made before the last `dropLive` is stale, since a frame after it announces again.
    private func adopt(_ size: CGSize, from sink: StreamSink, generation: Int) {
        guard sink === self.sink, sink.generation == generation else { return }
        liveSize = size
        frame = nil
    }

    nonisolated private static func makeLiveLayer() -> CALayer {
        let layer = CALayer()
        layer.contentsGravity = .resizeAspectFill
        layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        return layer
    }

    /// Fills in with single captures while the stream stalls, and returns once the window is
    /// gone or resized, so the caller measures the crop again.
    private func watch(
        _ window: SCWindow, sink: StreamSink, filter: SCContentFilter,
        configuration: SCStreamConfiguration
    ) async {
        var lastCheck = ContinuousClock.now
        var lastStill = ContinuousClock.now
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.captureInterval)
            guard !Task.isCancelled else { return }
            let now = ContinuousClock.now
            if now - sink.lastFrame > Self.stallAfter, now - lastStill >= Self.stillInterval,
                let image = try? await SCScreenshotManager.captureImage(
                    contentFilter: filter, configuration: configuration)
            {
                lastStill = .now
                show(image)
            }
            guard ContinuousClock.now - lastCheck > Self.windowCheckInterval else { continue }
            lastCheck = .now
            if Self.windowSize(id: window.windowID) != window.frame.size { return }
        }
    }

    private static func windowSize(id: CGWindowID) -> CGSize? {
        let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]]
        guard let entry = info?.first(where: { $0[kCGWindowNumber as String] as? Int == Int(id) }),
            let bounds = entry[kCGWindowBounds as String] as? NSDictionary
        else { return nil }
        return CGRect(dictionaryRepresentation: bounds as CFDictionary)?.size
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
        // The shown frame and the one Core Animation may still be drawing stay out of the pool.
        configuration.queueDepth = 5
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        return configuration
    }
}

/// `CALayer` is not `Sendable`; the sink only sets its `contents`, under its lock and inside an
/// explicit transaction, which Core Animation allows off the main thread.
private struct SharedLayer: @unchecked Sendable {
    let layer: CALayer
}

/// A frame's pixel buffer, held only to keep its surface out of the stream's pool; never read.
private struct HeldBuffer: @unchecked Sendable {
    let pixels: CVPixelBuffer
}

/// Puts complete stream frames on the mirror's layer from the stream's queue, and tells the
/// main actor only of the first frame after a `drop` and of size changes. Idle frames (an
/// unchanged screen) count as signs of life, so a still screen is not taken for a stalled stream.
private final class StreamSink: NSObject, SCStreamOutput, Sendable {
    private struct State {
        var buffer: HeldBuffer?
        var announced: CGSize?
        var generation = 0
        var shown = 0
        var lastFrame = ContinuousClock.now
        var retired = false
    }

    let queue = DispatchQueue(label: "dev.shiba.notch.mirror", qos: .userInteractive)
    private let layer: SharedLayer
    private let onSize: @Sendable (StreamSink, CGSize, Int) -> Void
    private let state = Mutex(State())

    init(layer: CALayer, onSize: @escaping @Sendable (StreamSink, CGSize, Int) -> Void) {
        self.layer = SharedLayer(layer: layer)
        self.onSize = onSize
    }

    var lastFrame: ContinuousClock.Instant { state.withLock { $0.lastFrame } }
    var generation: Int { state.withLock { $0.generation } }
    var shownFrames: Int { state.withLock { $0.shown } }

    /// Clears the layer; the next frame puts it back and is announced again.
    func drop() {
        state.withLock { state in
            state.buffer = nil
            state.announced = nil
            state.generation += 1
            layer.layer.contents = nil
        }
    }

    /// Stops putting frames on the layer; what is shown stays until the next sink's frame.
    func retire() {
        state.withLock { $0.retired = true }
    }

    func stream(
        _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen else { return }
        switch Self.status(of: sampleBuffer) {
        case .idle:
            state.withLock { $0.lastFrame = .now }
        case .complete:
            guard let pixels = sampleBuffer.imageBuffer else { return }
            show(pixels)
        default:
            return
        }
    }

    private func show(_ pixels: CVPixelBuffer) {
        guard let surface = CVPixelBufferGetIOSurface(pixels)?.takeUnretainedValue() else {
            return
        }
        let size = CGSize(
            width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels))
        let held = HeldBuffer(pixels: pixels)
        let announce: Int? = state.withLock { state in
            guard !state.retired else { return nil }
            state.lastFrame = .now
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.layer.contents = surface
            CATransaction.commit()
            state.buffer = held
            state.shown += 1
            guard state.announced != size else { return nil }
            state.announced = size
            return state.generation
        }
        if let announce { onSize(self, size, announce) }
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
