import NotchCore
import SwiftUI

/// The expanded row's phase avatar: each phase has its own art, and the row's text label
/// repeats the phase, so neither motion nor art is the only channel. 28pt draws the 16px sprite
/// at 3 device pixels per pixel on a 2x display.
struct SessionAvatar: View {
    let phase: AgentPhase
    let isAnimating: Bool
    @AppStorage(AvatarTheme.defaultsKey) private var theme: AvatarTheme = .zoo
    @AppStorage(AvatarStyle.defaultsKey) private var style: AvatarStyle = .pixel

    private static let size: CGFloat = 28

    var body: some View {
        PixelSpriteView(
            sprite: theme.sprite(for: phase),
            playback: isAnimating && phase != .ended ? .loop : .still,
            style: style
        )
            .id(phase)
            .transition(.opacity)
            .frame(width: Self.size, height: Self.size)
            .animation(.easeOut(duration: 0.2), value: phase)
            .accessibilityHidden(true)
    }
}

/// Collapsed-wing avatar: new art moves for about a second and a half, then holds frame 0. It
/// never loops, because a dismissed notch must not nag and this view stays mounted behind the
/// expanded panel. Any size under one point per pixel would round to 1 device pixel.
struct MiniAvatar: View {
    let sprite: PixelSprite
    @AppStorage(AvatarStyle.defaultsKey) private var style: AvatarStyle = .pixel

    var body: some View {
        PixelSpriteView(sprite: sprite, playback: .once, style: style)
            // New art is a new view, which is what starts its one play.
            .id(sprite.name)
            .transition(.opacity)
            .frame(width: sprite.wingWidth, height: sprite.wingWidth)
            .animation(.easeOut(duration: 0.2), value: sprite.name)
    }
}

/// A finished turn's avatar: the chosen mood (bobbing olives or swaying lily) in Zoo, the shiba's
/// trumpet in Shibapawpaw. 24pt draws the 24px sprite at 2 device pixels per pixel
/// on a 2x display. The row's "Finished" title carries the meaning, so the art stays decorative.
struct FinishedAvatar: View {
    @AppStorage(AvatarTheme.defaultsKey) private var theme: AvatarTheme = .zoo
    @AppStorage(FinishedMood.defaultsKey) private var mood: FinishedMood = .dark
    @AppStorage(AvatarStyle.defaultsKey) private var style: AvatarStyle = .pixel

    var body: some View {
        let sprite = theme.finishedSprite(mood: mood)
        PixelSpriteView(sprite: sprite, playback: .loop, style: style)
            .id(sprite.name)
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)
    }
}

/// A failing CI run's avatar: a glinting chili, or the shiba under a rain cloud. The card's
/// "CI failing" title carries the meaning, so the art stays decorative.
struct CIFailingAvatar: View {
    @AppStorage(AvatarTheme.defaultsKey) private var theme: AvatarTheme = .zoo
    @AppStorage(AvatarStyle.defaultsKey) private var style: AvatarStyle = .pixel

    var body: some View {
        PixelSpriteView(sprite: theme.failingCISprite, playback: .loop, style: style)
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
