import NotchCore
import SwiftUI

/// The expanded row's phase avatar. The ring and glyph carry the phase; the row's text label
/// repeats it, so motion is never the only channel.
struct SessionAvatar: View {
    let phase: AgentPhase
    let isAnimating: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let size: CGFloat = 28
    private static let secondsPerTurn = 1.2

    private var isSpinning: Bool { isAnimating && phase == .working }

    var body: some View {
        ZStack {
            Circle().fill(Theme.surfaceAvatar)
            Circle().inset(by: 1).stroke(Theme.progressTrack, lineWidth: 2)
            ring
            glyph
        }
        .frame(width: Self.size, height: Self.size)
        .animation(.easeOut(duration: 0.2), value: phase)
        .accessibilityHidden(true)
    }

    /// Under reduce motion the ring crossfades between phases instead of sweeping its trim.
    @ViewBuilder private var ring: some View {
        if reduceMotion {
            phaseRing.id(phase).transition(.opacity)
        } else {
            phaseRing
        }
    }

    /// TimelineView rather than repeatForever: `paused` stops redraws outright when the row
    /// scrolls away or the phase stops working.
    private var phaseRing: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !isSpinning)) { context in
            Circle()
                .inset(by: 1)
                .trim(from: 0, to: ringEnd)
                .stroke(phase.ringColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: phase)
                .rotationEffect(.degrees(angle(at: context.date)))
                // Leaving .working jumps from the live angle to -90; animating that gap would
                // spin the ring backwards by up to 450 degrees.
                .transaction { $0.animation = nil }
        }
    }

    private var ringEnd: CGFloat {
        switch phase {
        case .working: isSpinning ? 0.28 : 0.75
        case .waitingForApproval, .needsInput: 1
        case .idle, .ended: 0
        }
    }

    private func angle(at date: Date) -> Double {
        guard isSpinning else { return -90 }
        let turn = date.timeIntervalSinceReferenceDate
            .truncatingRemainder(dividingBy: Self.secondsPerTurn)
        return turn / Self.secondsPerTurn * 360
    }

    private var glyph: some View {
        Image(systemName: phase.avatarSymbol)
            .font(.system(size: phase.avatarSymbolSize, weight: .semibold))
            .foregroundStyle(phase == .working ? Theme.textPrimary : phase.color)
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            .symbolEffect(
                .pulse,
                options: .repeating,
                isActive: isAnimating && phase == .waitingForApproval
            )
    }
}

/// Collapsed-wing avatar: too small for a glyph, and deliberately static so a dismissed notch
/// never nags. An arriving approval auto-expands the panel instead. Needs-input draws a dotted
/// ring so it differs from waiting-for-approval by shape, not only by orange versus yellow.
struct MiniAvatar: View {
    let phase: AgentPhase

    private static let dottedRing = StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0, 3.3])
    private static let solidRing = StrokeStyle(lineWidth: 1.5, lineCap: .round)

    var body: some View {
        ZStack {
            Circle()
                .inset(by: 0.75)
                .trim(from: 0, to: phase == .working ? 0.75 : 1)
                .stroke(
                    phase.ringColor,
                    style: phase == .needsInput ? Self.dottedRing : Self.solidRing
                )
                .rotationEffect(.degrees(-90))
            Circle().fill(phase.color).frame(width: 4, height: 4)
        }
        .frame(width: 10, height: 10)
        .animation(.easeOut(duration: 0.2), value: phase)
    }
}

extension AgentPhase {
    var color: Color {
        switch self {
        case .working: Theme.statusWorking
        case .waitingForApproval: Theme.statusAttention
        case .needsInput: Theme.statusInput
        case .idle, .ended: Theme.textTertiary
        }
    }

    var ringColor: Color {
        switch self {
        case .working, .waitingForApproval, .needsInput: color
        case .idle, .ended: Theme.progressTrack
        }
    }

    var textColor: Color {
        switch self {
        case .working: Theme.statusWorkingText
        case .waitingForApproval: Theme.statusAttention
        case .needsInput: Theme.statusInput
        case .idle, .ended: Theme.statusNeutral
        }
    }

    var avatarSymbol: String {
        switch self {
        case .working, .idle, .ended: "sparkle"
        case .waitingForApproval: "hand.raised.fill"
        case .needsInput: "text.bubble.fill"
        }
    }

    var avatarSymbolSize: CGFloat {
        switch self {
        case .working, .idle, .ended: 12
        case .waitingForApproval, .needsInput: 11
        }
    }

    var label: String {
        switch self {
        case .working: "Working"
        case .waitingForApproval: "Waiting for approval"
        case .needsInput: "Needs input"
        case .idle: "Idle"
        case .ended: "Ended"
        }
    }
}
