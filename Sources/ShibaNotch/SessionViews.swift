import NotchCore
import SwiftUI

struct SessionsSection: View {
    let sessions: [AgentSession]
    var links: [String: SessionLink] = [:]
    let onOpen: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let rowTransition = AnyTransition.asymmetric(
        insertion: .opacity,
        removal: .opacity.combined(with: .offset(y: -4))
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionHeader(title: "Sessions", count: sessions.count)
            if sessions.isEmpty { SessionsEmptyState() }
            ForEach(sessions) { session in
                SessionRow(session: session, link: links[session.id])
                    .opensSession { onOpen(session.id) }
                    .transition(reduceMotion ? .opacity : Self.rowTransition)
            }
        }
        .animation(.easeOut(duration: 0.2), value: sessions.map(\.id))
    }
}

/// White dot-matrix horses gallop round an oval above the hint. They play only while the
/// expanded panel shows them; under Reduce Motion they hold frame 0.
struct SessionsEmptyState: View {
    // True until told otherwise, so a missed first callback never freezes the horses.
    @State private var isOnScreen = true

    private static let horses = PixelSprite.horseCarousel
    // 1.5pt is 3 device pixels per art pixel on a 2x display; PixelSpriteView only draws
    // whole device pixels, so any other size would round the dots down.
    private static let pointsPerPixel: CGFloat = 1.5

    var body: some View {
        VStack(spacing: 6) {
            // Always dots, whatever the avatar style: the horses are dot-matrix art, and the
            // pixel style would draw them as solid grey blocks.
            PixelSpriteView(sprite: Self.horses, isAnimating: isOnScreen, style: .dots)
                .frame(
                    width: CGFloat(Self.horses.width) * Self.pointsPerPixel,
                    height: CGFloat(Self.horses.height) * Self.pointsPerPixel
                )
                .accessibilityHidden(true)
            VStack(spacing: 2) {
                Text("No sessions")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("Claude Code sessions show up here once the ShibaNotch hooks are installed.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .onScrollVisibilityChange(threshold: 0.2) { isOnScreen = $0 }
        .accessibilityElement(children: .combine)
    }
}

struct SessionRow: View {
    let session: AgentSession
    var link: SessionLink?
    // True until told otherwise, so a missed first callback never freezes a visible sprite.
    @State private var isOnScreen = true

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            SessionAvatar(phase: session.phase, isAnimating: isOnScreen)
                .frame(width: glyphColumnWidth, height: glyphColumnWidth)
            VStack(alignment: .leading, spacing: 1) {
                titleLine
                SessionMetaLine(link: link, lastEventAt: session.lastEventAt)
                if let detail = session.activity ?? session.lastMessage, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(detailColor)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .onScrollVisibilityChange(threshold: 0.2) { isOnScreen = $0 }
        .accessibilityElement(children: .combine)
    }

    // A tool label replaces the message, so only a shown prompt gets shiba's color.
    private var detailColor: Color {
        session.activity == nil && session.lastMessageIsPrompt
            ? Theme.textUserPrompt : Theme.textSecondary
    }

    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(session.projectName)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .layoutPriority(1)
            Text(session.phase.label)
                .font(.system(size: 11))
                .foregroundStyle(session.phase.textColor)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 8)
            if let link { SessionPRStatus(link: link) }
        }
    }
}
