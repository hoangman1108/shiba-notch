import AppKit
import NotchCore
import SwiftUI

/// ShibaNotch's drawn paw: a main pad and four toes, all ellipses in a unit square.
struct PawGlyph: Shape {
    private static let pads: [CGRect] = [
        CGRect(x: 0.20, y: 0.44, width: 0.60, height: 0.50),
        CGRect(x: 0.00, y: 0.26, width: 0.20, height: 0.26),
        CGRect(x: 0.22, y: 0.02, width: 0.22, height: 0.30),
        CGRect(x: 0.56, y: 0.02, width: 0.22, height: 0.30),
        CGRect(x: 0.80, y: 0.26, width: 0.20, height: 0.26),
    ]

    func path(in rect: CGRect) -> Path {
        Path { path in
            for pad in Self.pads {
                path.addEllipse(in: CGRect(
                    x: rect.minX + pad.minX * rect.width,
                    y: rect.minY + pad.minY * rect.height,
                    width: pad.width * rect.width,
                    height: pad.height * rect.height
                ))
            }
        }
    }
}

/// Radius 6 inside the 14pt card's 8pt padding stays concentric.
struct ToolTile: View {
    let symbol: String

    init(toolName: String) {
        symbol = Self.symbol(for: toolName)
    }

    init(symbol: String) {
        self.symbol = symbol
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.textPrimary)
            .frame(width: 24, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.surfaceControl)
            )
            .accessibilityHidden(true)
    }

    static func symbol(for toolName: String) -> String {
        switch toolName {
        case "Bash": return "terminal"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "pencil.and.list.clipboard"
        case "Read": return "doc.text"
        case "WebFetch", "WebSearch": return "globe"
        case "AskUserQuestion": return "questionmark.bubble"
        default: break
        }
        return toolName.hasPrefix("mcp__") ? "puzzlepiece.extension" : "wrench.adjustable"
    }
}

/// One Core Animation drain empties the ring by the deadline; only the number redraws each
/// second.
struct CountdownRing: View {
    let createdAt: Date
    let deadline: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fraction: CGFloat
    @State private var isUrgent: Bool

    private static let urgentSeconds = 5

    init(createdAt: Date, deadline: Date) {
        self.createdAt = createdAt
        self.deadline = deadline
        let now = Date()
        let initialFraction = Self.fraction(createdAt: createdAt, deadline: deadline, at: now)
        _fraction = State(initialValue: initialFraction)
        let initialRemaining = Self.remaining(until: deadline, at: now)
        _isUrgent = State(initialValue: initialRemaining <= Self.urgentSeconds)
    }

    var body: some View {
        ZStack {
            CountdownRingLayer(
                fraction: fraction, deadline: deadline, isUrgent: isUrgent,
                drains: !reduceMotion)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = Self.remaining(until: deadline, at: context.date)
                Text("\(remaining)")
                    .font(.system(size: 9, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isUrgent ? Theme.statusDangerText : Theme.textSecondary)
                    .accessibilityLabel(Self.spokenRemaining(remaining))
                    .onChange(of: remaining) { _, value in
                        tick(remaining: value, at: context.date)
                    }
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityElement(children: .combine)
    }

    private func tick(remaining: Int, at date: Date) {
        let urgent = remaining <= Self.urgentSeconds
        if urgent != isUrgent {
            isUrgent = urgent
            // The ring's color change is silent to VoiceOver; warn once before the timeout.
            if urgent, remaining > 0 {
                AccessibilityNotification.Announcement(
                    "Approval expires in \(remaining) seconds"
                ).post()
            }
        }
        if reduceMotion {
            fraction = Self.fraction(createdAt: createdAt, deadline: deadline, at: date)
        }
    }

    private static func spokenRemaining(_ seconds: Int) -> String {
        seconds == 1 ? "1 second left" : "\(seconds) seconds left"
    }

    private static func remaining(until deadline: Date, at date: Date) -> Int {
        max(0, Int(deadline.timeIntervalSince(date).rounded()))
    }

    private static func fraction(createdAt: Date, deadline: Date, at date: Date) -> CGFloat {
        let total = deadline.timeIntervalSince(createdAt)
        guard total > 0 else { return 0 }
        return CGFloat(min(1, max(0, deadline.timeIntervalSince(date) / total)))
    }
}

/// The ring's track and arc as shape layers. A SwiftUI trim animation re-renders the stroke on
/// the main thread at the display's full rate for the whole approval window; this drain runs in
/// the render server at a capped rate. The view is rebuilt on every expand, so a drain starts
/// from the time actually left.
private struct CountdownRingLayer: NSViewRepresentable {
    let fraction: CGFloat
    let deadline: Date
    let isUrgent: Bool
    let drains: Bool

    func makeNSView(context: Context) -> CountdownRingView { CountdownRingView() }

    func updateNSView(_ view: CountdownRingView, context: Context) {
        view.update(fraction: fraction, deadline: deadline, isUrgent: isUrgent, drains: drains)
    }
}

final class CountdownRingView: NSView {
    private static let drainKey = "drain"
    private static let lineWidth: CGFloat = 2
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    private var drainingTo: Date?
    private var shownUrgent: Bool?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for shape in [track, arc] {
            shape.fillColor = nil
            shape.lineWidth = Self.lineWidth
            shape.lineCap = .round
            layer?.addSublayer(shape)
        }
        track.strokeColor = Self.cgColor(Theme.progressTrack)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used from a nib") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let inset = bounds.insetBy(dx: 1, dy: 1)
        let path = CGMutablePath()
        // From 12 o'clock, clockwise on the flipped layer.
        path.addArc(
            center: CGPoint(x: inset.midX, y: inset.midY), radius: inset.width / 2,
            startAngle: -.pi / 2, endAngle: .pi * 3 / 2, clockwise: false)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shape in [track, arc] {
            shape.frame = bounds
            shape.path = path
        }
        CATransaction.commit()
    }

    func update(fraction: CGFloat, deadline: Date, isUrgent: Bool, drains: Bool) {
        if shownUrgent != isUrgent {
            CATransaction.begin()
            CATransaction.setAnimationDuration(shownUrgent == nil ? 0 : 0.2)
            arc.strokeColor = Self.cgColor(isUrgent ? Theme.statusDanger : Theme.statusAttention)
            CATransaction.commit()
            shownUrgent = isUrgent
        }
        guard drains else {
            drainingTo = nil
            arc.removeAnimation(forKey: Self.drainKey)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            arc.strokeEnd = fraction
            CATransaction.commit()
            return
        }
        guard drainingTo != deadline else { return }
        drainingTo = deadline
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The model keeps the starting value, so a snapshot shows the ring as it is now.
        arc.strokeEnd = fraction
        CATransaction.commit()
        let remaining = deadline.timeIntervalSinceNow
        guard remaining > 0 else { return }
        let drain = CABasicAnimation(keyPath: "strokeEnd")
        drain.fromValue = fraction
        drain.toValue = 0
        drain.duration = remaining
        drain.fillMode = .forwards
        drain.isRemovedOnCompletion = false
        // A 22pt ring moves about 2pt a second; 30 Hz is smooth and spares a 120 Hz display.
        drain.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 30)
        arc.add(drain, forKey: Self.drainKey)
    }

    /// Dynamic system colors resolved for the panel's dark appearance.
    private static func cgColor(_ color: Color) -> CGColor {
        var resolved = NSColor(color).cgColor
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            resolved = NSColor(color).cgColor
        }
        return resolved
    }
}

/// Static on purpose: empty states sit in a panel opened many times a day.
struct EmptyIllustration: View {
    var body: some View {
        ZStack {
            Circle().fill(Theme.surfaceCard)
            Circle().strokeBorder(Theme.surfaceCardRing, lineWidth: 1)
            PawGlyph().fill(Theme.textTertiary).frame(width: 18, height: 18)
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Theme.statusSuccess)
                .background(Circle().fill(Theme.notchBackground).padding(-1))
                .offset(x: 13, y: 13)
        }
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }
}

struct EmptyStateRow: View {
    let title: String
    let subtitle: String

    var body: some View {
        // The illustration overhangs the 28pt glyph column so the title keeps the 46pt text
        // edge that session and PR titles use.
        HStack(spacing: 10) {
            EmptyIllustration().frame(width: glyphColumnWidth)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// As wide as its content up to `maxWidth`, and narrower when offered less. A flexible
/// `frame(maxWidth:)` would always take the full cap; `fixedSize` would never give way.
struct CappedWidth: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let width = min(proposal.width ?? maxWidth, maxWidth)
        return content.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
