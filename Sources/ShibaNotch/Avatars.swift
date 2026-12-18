import NotchCore
import SwiftUI

/// The expanded row's phase avatar: each phase is its own animal, and the row's text label
/// repeats the phase, so neither motion nor art is the only channel. 28pt draws the 16px sprite
/// at 3 device pixels per pixel on a 2x display.
struct SessionAvatar: View {
    let phase: AgentPhase
    let isAnimating: Bool
    @AppStorage(AvatarStyle.defaultsKey) private var style: AvatarStyle = .pixel

    private static let size: CGFloat = 28

    var body: some View {
        PixelSpriteView(
            sprite: phase.sprite,
            isAnimating: isAnimating && phase != .ended,
            style: style
        )
            .id(phase)
            .transition(.opacity)
            .frame(width: Self.size, height: Self.size)
            .animation(.easeOut(duration: 0.2), value: phase)
            .accessibilityHidden(true)
    }
}

/// Collapsed-wing avatar: frame 0 only, because a dismissed notch must never nag and this view
/// stays mounted behind the expanded panel. An arriving approval auto-expands the panel instead.
/// 16pt is exactly 2 device pixels per art pixel on a 2x display; smaller would round to 1.
struct MiniAvatar: View {
    let phase: AgentPhase
    @AppStorage(AvatarStyle.defaultsKey) private var style: AvatarStyle = .pixel

    private static let size: CGFloat = 16

    var body: some View {
        PixelSpriteView(sprite: phase.sprite, isAnimating: false, style: style)
            .id(phase)
            .transition(.opacity)
            .frame(width: Self.size, height: Self.size)
            .animation(.easeOut(duration: 0.2), value: phase)
    }
}

/// A finished turn's avatar, in the chosen mood (bobbing olives or swaying lily) and the user's
/// avatar style (a halftone in dots). 24pt draws the 24px sprite at 2 device pixels per pixel
/// on a 2x display. The row's "Finished" title carries the meaning, so the art stays decorative.
struct FinishedAvatar: View {
    @AppStorage(FinishedMood.defaultsKey) private var mood: FinishedMood = .dark
    @AppStorage(AvatarStyle.defaultsKey) private var style: AvatarStyle = .pixel

    var body: some View {
        PixelSpriteView(sprite: mood.sprite, isAnimating: true, style: style)
            .id(mood)
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)
    }
}

/// A failing CI run's avatar: a glinting chili in the user's avatar style. The card's
/// "CI failing" title carries the meaning, so the art stays decorative.
struct CIFailingAvatar: View {
    @AppStorage(AvatarStyle.defaultsKey) private var style: AvatarStyle = .pixel

    var body: some View {
        PixelSpriteView(sprite: .chiliPepper, isAnimating: true, style: style)
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)
    }
}

extension AgentPhase {
    var textColor: Color {
        switch self {
        case .working: Theme.statusWorkingText
        case .waitingForApproval: Theme.statusAttention
        case .needsInput: Theme.statusInput
        case .idle, .ended: Theme.statusNeutral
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
