import NotchCore
import SwiftUI

/// The Simulator tab: the live mirror with its controls bar on the left; device, deep link and
/// the user's apps on the right.
struct SimulatorSection: View {
    let model: SimulatorModel

    var body: some View {
        Group {
            switch model.status {
            case .loading:
                SimulatorPlaceholder(text: "Looking for simulators…", showsProgress: true)
            case .noDevice:
                NoSimulatorCard(model: model)
            case let .failed(message):
                ErrorBanner(text: message)
            case .ready:
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 8) {
                        SimulatorMirrorView(mirror: model.mirror)
                        SimulatorControlsBar(model: model)
                    }
                    .frame(width: SimulatorMirrorView.width)
                    SimulatorSidebar(model: model)
                }
            }
        }
        .task { await model.watchDevices() }
        .task(id: model.mirrorKey) { await model.runMirror() }
    }
}

private struct SimulatorPlaceholder: View {
    let text: String
    var showsProgress = false

    var body: some View {
        HStack(spacing: 8) {
            if showsProgress { ProgressView().controlSize(.small) }
            Text(text).font(.callout).foregroundStyle(Theme.textSecondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground())
    }
}

private struct NoSimulatorCard: View {
    let model: SimulatorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("No simulator is running", systemImage: "iphone.slash")
                .font(.callout.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("Boot one here, or run your app from Xcode.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            DevicePicker(model: model, title: "Boot a device")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground())
    }
}

/// The device's screen, sized to the mirror's width at the screen's own aspect.
struct SimulatorMirrorView: View {
    let mirror: SimulatorMirror
    static let width: CGFloat = 200
    private static let radius: CGFloat = 24

    private var aspect: CGFloat {
        if let size = mirror.liveSize { return size.width / size.height }
        if let frame = mirror.frame { return CGFloat(frame.width) / CGFloat(frame.height) }
        if let size = mirror.screenSize { return size.width / size.height }
        return 9 / 19.5
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        ZStack {
            shape.fill(Theme.surfaceCard)
            if mirror.liveSize != nil {
                LiveSurfaceView(surface: mirror.liveLayer, cornerRadius: Self.radius)
            } else if let frame = mirror.frame {
                Image(decorative: frame, scale: 1).resizable().interpolation(.medium)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: Self.width, height: Self.width / aspect)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.imageOutline, lineWidth: 1))
        .accessibilityElement()
        .accessibilityLabel("Simulator screen")
    }
}

/// Hosts the mirror's stream layer, which the mirror updates without SwiftUI.
private struct LiveSurfaceView: NSViewRepresentable {
    let surface: CALayer
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> LiveSurfaceHost {
        LiveSurfaceHost(surface: surface, cornerRadius: cornerRadius)
    }

    func updateNSView(_ view: LiveSurfaceHost, context: Context) {}
}

final class LiveSurfaceHost: NSView {
    private let surface: CALayer

    init(surface: CALayer, cornerRadius: CGFloat) {
        self.surface = surface
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.addSublayer(surface)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used from a nib") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        surface.frame = bounds
    }
}

/// Pause, screenshot, record, appearance and the 9:41 clock, for the shown device.
private struct SimulatorControlsBar: View {
    let model: SimulatorModel

    var body: some View {
        HStack(spacing: 4) {
            SimulatorControlButton(
                symbol: model.isPaused ? "play.fill" : "pause.fill",
                help: model.isPaused ? "Resume the mirror" : "Pause the mirror",
                isOn: model.isPaused
            ) { model.isPaused.toggle() }
            SimulatorControlButton(
                symbol: "camera", help: "Save a screenshot to the Desktop",
                isBusy: model.busy.contains(.screenshot)
            ) { Task { await model.takeScreenshot() } }
            RecordButton(model: model)
            SimulatorControlButton(
                symbol: model.appearance == .dark ? "moon.fill" : "sun.max",
                help: model.appearance == .dark ? "Switch to light mode" : "Switch to dark mode",
                isBusy: model.busy.contains(.appearance)
            ) { Task { await model.toggleAppearance() } }
            SimulatorControlButton(
                text: "9:41",
                help: model.clockOverridden ? "Show the real status bar" : "Set the clock to 9:41",
                isOn: model.clockOverridden, isBusy: model.busy.contains(.clock)
            ) { Task { await model.toggleClock() } }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surfaceCard))
    }
}

private struct RecordButton: View {
    let model: SimulatorModel

    var body: some View {
        if let since = model.recordingSince {
            Button { Task { await model.toggleRecording() } } label: {
                HStack(spacing: 4) {
                    Circle().fill(Theme.statusDanger).frame(width: 7, height: 7)
                    TimelineView(.periodic(from: since, by: 1)) { context in
                        Text(Duration.seconds(context.date.timeIntervalSince(since))
                            .formatted(.time(pattern: .minuteSecond)))
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.statusDangerText)
                    }
                }
                .frame(minWidth: 52, minHeight: 26)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Theme.statusDanger.opacity(0.18)))
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(PressScaleStyle(scale: 0.96))
            .help("Stop recording and save to the Desktop")
            .accessibilityLabel("Stop recording")
        } else {
            SimulatorControlButton(
                symbol: "record.circle", help: "Record the screen to the Desktop",
                isBusy: model.busy.contains(.record)
            ) { Task { await model.toggleRecording() } }
        }
    }
}

private struct SimulatorControlButton: View {
    var symbol: String?
    var text: String?
    let help: String
    var isOn = false
    var isBusy = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if isBusy {
                    ProgressView().controlSize(.mini)
                } else if let symbol {
                    Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                } else if let text {
                    Text(text).font(.system(size: 11, weight: .semibold).monospacedDigit())
                }
            }
            .foregroundStyle(isOn ? Theme.textPrimary : Theme.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 26)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill))
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(PressScaleStyle(scale: 0.96))
        .disabled(isBusy)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var fill: Color {
        if isOn { return Theme.surfaceControlHover }
        return isHovered ? Theme.surfaceControl : Theme.surfaceNone
    }
}

/// Device, how the mirror is fed, the deep link field, the user's apps and the last result.
private struct SimulatorSidebar: View {
    let model: SimulatorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                DevicePicker(model: model, title: model.device?.name ?? "Simulator")
                Text(subtitle)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.textTertiary)
                MirrorModeLine(mirror: model.mirror)
            }
            DeepLinkField(model: model)
            if let notice = model.notice { NoticeLine(notice: notice, model: model) }
            YourApps(model: model)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var subtitle: String {
        var parts = [model.device?.runtime ?? ""]
        if let size = model.mirror.screenSize {
            parts.append("\(Int(size.width)) × \(Int(size.height))")
        }
        return parts.joined(separator: " · ")
    }
}

/// Booted devices to show, and shut ones to boot.
private struct DevicePicker: View {
    let model: SimulatorModel
    let title: String

    var body: some View {
        Menu {
            let booted = model.devices.filter(\.isBooted)
            if !booted.isEmpty {
                Section("Running") { ForEach(booted) { item($0) } }
            }
            Section("Boot") { ForEach(model.devices.filter { !$0.isBooted }) { item($0) } }
        } label: {
            HStack(spacing: 4) {
                Text(title).font(.headline).foregroundStyle(Theme.textPrimary)
                if model.busy.contains(.boot) {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(PressScaleStyle(scale: 0.96))
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Device: \(title)")
    }

    private func item(_ device: SimDevice) -> some View {
        Button("\(device.name) · \(device.runtime)") { Task { await model.pick(device) } }
    }
}

private struct MirrorModeLine: View {
    let mirror: SimulatorMirror

    var body: some View {
        switch mirror.mode {
        case .slow(.noPermission):
            Button("Low frame rate · Allow screen recording for live view") {
                mirror.requestPermission()
            }
            .buttonStyle(PressScaleStyle(scale: 0.98))
            .font(.caption)
            .foregroundStyle(Theme.statusWarning)
        case .slow(.noWindow):
            Text("Low frame rate · Open the device in Simulator for live view")
                .font(.caption)
                .foregroundStyle(Theme.statusWarning)
        case .live, nil:
            EmptyView()
        }
        if let error = mirror.error {
            Text(error).font(.caption).foregroundStyle(Theme.statusDangerText).lineLimit(2)
        }
    }
}

private struct DeepLinkField: View {
    @Bindable var model: SimulatorModel

    private var canOpen: Bool {
        !model.deepLink.trimmingCharacters(in: .whitespaces).isEmpty
            && !model.busy.contains(.link)
    }

    var body: some View {
        HStack(spacing: 4) {
            TextField("URL or deep link", text: $model.deepLink)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .onSubmit { if canOpen { open() } }
                .padding(.leading, 6)
            Button("Open", action: open)
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                .disabled(!canOpen)
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surfaceCard))
    }

    private func open() { Task { await model.openDeepLink() } }
}

private struct NoticeLine: View {
    let notice: SimulatorModel.Notice
    let model: SimulatorModel

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: notice.isError ? "exclamationmark.triangle.fill" : "checkmark")
                .foregroundStyle(notice.isError ? Theme.statusWarning : Theme.statusSuccess)
            Text(notice.text)
                .foregroundStyle(notice.isError ? Theme.statusDangerText : Theme.textSecondary)
                .lineLimit(2)
                .truncationMode(.middle)
            if notice.file != nil {
                Button("Show in Finder", action: model.revealNoticeFile)
                    .buttonStyle(PressScaleStyle(scale: 0.96))
                    .foregroundStyle(Theme.textPrimary)
            }
        }
        .font(.caption)
    }
}

private struct YourApps: View {
    let model: SimulatorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("YOUR APPS \(model.apps.count)")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 8)
                .accessibilityAddTraits(.isHeader)
            if model.apps.isEmpty {
                Text("Apps you install on this device show up here.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 8)
            }
            ForEach(model.apps) { app in
                AppRow(app: app) { Task { await model.launch(app) } }
            }
        }
    }
}

private struct AppRow: View {
    let app: SimApp
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(String(app.name.prefix(1)))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Theme.surfaceControl))
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name).font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(app.bundleID).font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if isHovered {
                    Text("Open").font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHovered ? Theme.surfaceHover : Theme.surfaceNone))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(PressScaleStyle(scale: 0.985))
        .onHover { isHovered = $0 }
        .accessibilityLabel("Open \(app.name)")
    }
}
