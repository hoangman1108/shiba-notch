import AppKit
import NotchCore
import SwiftUI

/// Decoded captures, so a redraw does not read a 2560×1600 PNG again.
@MainActor
enum CaptureImages {
    private static let cache: NSCache<NSURL, NSImage> = {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 30
        return cache
    }()

    static func image(at url: URL) -> NSImage? {
        if let image = cache.object(forKey: url as NSURL) { return image }
        guard let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}

/// A capture at the page's own aspect ratio with a 1pt white 10% outline, as every
/// screenshot and thumbnail gets.
struct CaptureImage: View {
    let file: URL
    var cornerRadius: CGFloat = 6

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if let image = CaptureImages.image(at: file) {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                Theme.surfaceCode
                    .overlay(Text("Image missing").font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary))
            }
        }
        .aspectRatio(CompareStage.aspect, contentMode: .fit)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
    }
}

/// The four comparison modes for a turn that has both shots.
struct CompareStage: View {
    static let aspect = WebSnapshotter.viewportSize.width / WebSnapshotter.viewportSize.height

    let turn: TurnCapture
    let mode: BeforeAfterMode

    var body: some View {
        if let before = turn.before.shot?.file, let after = turn.after?.shot?.file {
            switch mode {
            case .split: SplitCompare(before: before, after: after)
            case .sideBySide: sideBySide(before: before, after: after)
            case .blink: BlinkCompare(before: before, after: after)
            case .changes: changes(after: after)
            }
        }
    }

    private func sideBySide(before: URL, after: URL) -> some View {
        HStack(spacing: 8) {
            CaptureImage(file: before).overlay(alignment: .topLeading) { StageLabel("Before") }
            CaptureImage(file: after).overlay(alignment: .topLeading) { StageLabel("After") }
        }
    }

    @ViewBuilder private func changes(after: URL) -> some View {
        if let heatmap = turn.diff?.heatmap {
            CaptureImage(file: heatmap)
                .overlay(alignment: .topLeading) { StageLabel("Changed pixels") }
                .accessibilityLabel("Changed areas, \(turn.diff?.label ?? "")")
        } else {
            CaptureImage(file: after)
                .overlay {
                    StageStatus(
                        text: turn.diffError ?? "Comparing…", isError: turn.diffError != nil)
                }
        }
    }
}

/// Before on the leading side of a draggable divider, After on the trailing side.
private struct SplitCompare: View {
    let before: URL
    let after: URL
    @State private var fraction: CGFloat = 0.5
    @State private var width: CGFloat = 0

    var body: some View {
        CaptureImage(file: after)
            .overlay {
                GeometryReader { proxy in
                    let x = proxy.size.width * fraction
                    CaptureImage(file: before)
                        .mask(alignment: .leading) { Rectangle().frame(width: x) }
                    handle.position(x: x, y: proxy.size.height / 2)
                }
            }
            .overlay(alignment: .topLeading) { StageLabel("Before") }
            .overlay(alignment: .topTrailing) { StageLabel("After") }
            .contentShape(Rectangle())
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
            .modifier(SplitDrag(fraction: $fraction, width: width))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Before and after, split")
            .accessibilityValue("\(Int(fraction * 100)) percent before")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: fraction = min(1, fraction + 0.1)
                case .decrement: fraction = max(0, fraction - 0.1)
                @unknown default: break
                }
            }
    }

    private var handle: some View {
        ZStack {
            Rectangle().fill(Color.white).frame(width: 2)
            Circle()
                .fill(Color.white)
                .frame(width: 18, height: 18)
                .overlay(Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.black))
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
        }
        .frame(width: 18)
    }
}

/// Tracks the pointer 1:1 while dragging, clamped to the image.
private struct SplitDrag: ViewModifier {
    @Binding var fraction: CGFloat
    let width: CGFloat

    func body(content: Content) -> some View {
        content.highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { value in
            guard width > 0 else { return }
            fraction = min(1, max(0, value.location.x / width))
        })
    }
}

/// Swaps Before and After every 600 ms while the pointer is over it; the label names the
/// one showing, so the state never depends on the motion alone.
private struct BlinkCompare: View {
    let before: URL
    let after: URL
    @State private var isHovered = false
    @State private var showsBefore = false

    var body: some View {
        CaptureImage(file: showsBefore ? before : after)
            .overlay(alignment: .topLeading) { StageLabel(showsBefore ? "Before" : "After") }
            .overlay(alignment: .bottom) {
                if !isHovered {
                    Text("Hover to blink")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.6)))
                        .padding(8)
                }
            }
            .onHover { isHovered = $0 }
            .task(id: isHovered) {
                guard isHovered else {
                    showsBefore = false
                    return
                }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(600))
                    if !Task.isCancelled { showsBefore.toggle() }
                }
            }
            .accessibilityLabel(showsBefore ? "Before" : "After")
    }
}

/// A turn without both shots: what exists, and a line for what is missing or still running.
struct PartialStage: View {
    let turn: TurnCapture

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let file = turn.after?.shot?.file ?? turn.before.shot?.file {
                CaptureImage(file: file)
                    .overlay(alignment: .topLeading) {
                        StageLabel(turn.after?.shot != nil ? "After" : "Before")
                    }
                    .overlay { if let busy = busyText { StageStatus(text: busy, isError: false) } }
            } else if let busy = busyText {
                placeholder.overlay { StageStatus(text: busy, isError: false) }
            }
            ForEach(problems, id: \.self) { problem in
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.statusWarning)
                    .padding(.horizontal, 6)
            }
            if turn.isOpen, turn.before.shot != nil {
                Text("After is captured when the turn finishes")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 6)
            }
        }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Theme.surfaceCode)
            .aspectRatio(CompareStage.aspect, contentMode: .fit)
    }

    private var busyText: String? {
        if turn.after == .capturing { return "Capturing after…" }
        if turn.before == .capturing { return "Capturing before…" }
        return nil
    }

    private var problems: [String] {
        var lines: [String] = []
        if case let .failed(reason) = turn.before { lines.append("Before: \(reason)") }
        if case let .failed(reason)? = turn.after { lines.append("After: \(reason)") }
        return lines
    }
}

private struct StageLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.black.opacity(0.6)))
            .padding(6)
            .accessibilityHidden(true)
    }
}

private struct StageStatus: View {
    let text: String
    let isError: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isError {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.statusWarning)
            } else {
                ProgressView().controlSize(.small)
            }
            Text(text).foregroundStyle(Theme.textPrimary)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.black.opacity(0.7)))
    }
}

/// The Finished banner's before/after pair, 1pt white 10% outline each.
struct CaptureThumbnails: View {
    let turn: TurnCapture

    var body: some View {
        HStack(spacing: 4) {
            if let before = turn.before.shot?.file { thumb(before) }
            if let after = turn.after?.shot?.file { thumb(after) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Before and after screenshots")
    }

    private func thumb(_ file: URL) -> some View {
        CaptureImage(file: file, cornerRadius: 4).frame(width: 48, height: 30)
    }
}
