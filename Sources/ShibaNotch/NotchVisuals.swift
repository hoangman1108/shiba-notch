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
    let toolName: String

    var body: some View {
        Image(systemName: Self.symbol(for: toolName))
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
        default: break
        }
        return toolName.hasPrefix("mcp__") ? "puzzlepiece.extension" : "wrench.adjustable"
    }
}

/// One linear animation drains the ring to the deadline; only the number redraws each second.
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
            Circle().inset(by: 1).stroke(Theme.progressTrack, lineWidth: 2)
            Circle()
                .inset(by: 1)
                .trim(from: 0, to: fraction)
                .stroke(
                    isUrgent ? Theme.statusDanger : Theme.statusAttention,
                    style: StrokeStyle(lineWidth: 2, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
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
        .onAppear(perform: startDrain)
    }

    /// The panel's expanded view is rebuilt on every expand, so the drain restarts from the
    /// time actually left, not from the full window.
    private func startDrain() {
        let remaining = deadline.timeIntervalSinceNow
        guard !reduceMotion, remaining > 0 else { return }
        withAnimation(.linear(duration: remaining)) { fraction = 0 }
    }

    private func tick(remaining: Int, at date: Date) {
        let urgent = remaining <= Self.urgentSeconds
        if urgent != isUrgent {
            withAnimation(.easeOut(duration: 0.2)) { isUrgent = urgent }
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

/// A rounded square, unlike the round session avatars, so repos never read as sessions.
struct RepoMonogram: View {
    let repo: String

    var body: some View {
        let entry = Self.paletteEntry(for: repo)
        Text(Self.letters(for: repo))
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(entry.text)
            .frame(width: 20, height: 20)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(entry.fill))
            .accessibilityHidden(true)
    }

    static func letters(for repo: String) -> String {
        let name = repo.split(separator: "/").last ?? Substring(repo)
        let parts = name.split(whereSeparator: { "-_.".contains($0) })
        guard parts.count >= 2 else { return (parts.first?.prefix(2) ?? "").uppercased() }
        return (parts[0].prefix(1) + parts[1].prefix(1)).uppercased()
    }

    /// FNV-1a, never `String.hashValue`: that is reseeded per launch and would reshuffle colors.
    static func paletteEntry(for repo: String) -> (fill: Color, text: Color) {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in repo.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        let palette = Theme.monogramPalette
        return palette[Int(hash % UInt64(palette.count))]
    }
}

/// Static on purpose: empty states sit in a panel opened many times a day.
struct EmptyIllustration: View {
    enum Kind {
        case sleeping
        case caughtUp
    }

    let kind: Kind

    var body: some View {
        ZStack {
            Circle().fill(Theme.surfaceCard)
            Circle().strokeBorder(Theme.surfaceCardRing, lineWidth: 1)
            PawGlyph().fill(Theme.textTertiary).frame(width: 18, height: 18)
            badge
        }
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var badge: some View {
        switch kind {
        case .sleeping:
            Image(systemName: "zzz")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .offset(x: 13, y: -13)
        case .caughtUp:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Theme.statusSuccess)
                .background(Circle().fill(Theme.notchBackground).padding(-1))
                .offset(x: 13, y: 13)
        }
    }
}

struct EmptyStateRow: View {
    let kind: EmptyIllustration.Kind
    let title: String
    let subtitle: String

    var body: some View {
        // The illustration overhangs the 28pt glyph column so the title keeps the 46pt text
        // edge that session and PR titles use.
        HStack(spacing: 10) {
            EmptyIllustration(kind: kind).frame(width: glyphColumnWidth)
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
