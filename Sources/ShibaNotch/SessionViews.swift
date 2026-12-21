import NotchCore
import SwiftUI

struct SessionsSection: View {
    let sessions: [AgentSession]
    var links: [String: SessionLink] = [:]
    /// The running tool per session id, for the row's tag chip.
    var toolTags: [String: String] = [:]
    var gitPending: Set<String> = []
    var tokens: [String: Int] = [:]
    let onOpen: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Set while the pointer is over the rows, so none moves away from a click.
    @State private var heldOrder: [String]?

    private var rows: [AgentSession] {
        heldOrder.map(sessions.holding(order:)) ?? sessions
    }

    private static let rowTransition = AnyTransition.asymmetric(
        insertion: .opacity,
        removal: .opacity.combined(with: .offset(y: -4)).animation(.strongEaseOut(0.14))
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if sessions.isEmpty {
                CarouselEmptyState(
                    title: "No sessions",
                    subtitle: "Claude Code sessions show up here while they run."
                )
            }
            ForEach(rows) { session in
                SessionRow(
                    session: session,
                    link: links[session.id],
                    tool: toolTags[session.id],
                    isGitPending: gitPending.contains(session.id),
                    tokens: tokens[session.id]
                )
                    .opensSession { onOpen(session.id) }
                    .transition(reduceMotion ? .opacity : Self.rowTransition)
            }
        }
        .animation(.strongEaseOut(0.2), value: rows.map(\.id))
        .onHover { heldOrder = $0 ? rows.map(\.id) : nil }
    }
}

/// White dot-matrix horses, or shibas, gallop round an oval above the hint. They play only while
/// the expanded panel shows them; under Reduce Motion they hold frame 0.
struct CarouselEmptyState: View {
    let title: String
    let subtitle: String
    // True until told otherwise, so a missed first callback never freezes them.
    @State private var isOnScreen = true
    @AppStorage(AvatarTheme.defaultsKey) private var theme: AvatarTheme = .zoo

    // 1.5pt is 3 device pixels per art pixel on a 2x display; PixelSpriteView only draws
    // whole device pixels, so any other size would round the dots down.
    private static let pointsPerPixel: CGFloat = 1.5

    var body: some View {
        VStack(spacing: 6) {
            // Always dots, whatever the avatar style: the carousels are dot-matrix art, and the
            // pixel style would draw them as solid grey blocks.
            PixelSpriteView(
                sprite: theme.carousel, playback: isOnScreen ? .loop : .still, style: .dots)
                .frame(
                    width: CGFloat(theme.carousel.width) * Self.pointsPerPixel,
                    height: CGFloat(theme.carousel.height) * Self.pointsPerPixel
                )
                .accessibilityHidden(true)
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle)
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
    var tool: String?
    var isGitPending = false
    var tokens: Int?
    // True until told otherwise, so a missed first callback never freezes a visible sprite.
    @State private var isOnScreen = true

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            SessionAvatar(phase: session.phase, isAnimating: isOnScreen)
                .frame(width: glyphColumnWidth, height: glyphColumnWidth)
            // The status shares the title's baseline, so it lines up with the PR beside it.
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    titleLine
                    if let link {
                        SessionBranchLine(git: link.git)
                    } else if isGitPending {
                        SessionBranchLine.placeholder
                    }
                    if let detail = session.activity ?? session.lastMessage, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(detailColor)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                statusColumn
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
            Text(session.displayName)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .layoutPriority(1)
            if session.agent == .codex {
                Text(session.agent.productName)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .fixedSize()
            }
            if let tool { ToolTagChip(tool: tool) }
            Spacer(minLength: 8)
            if let link { SessionPRStatus(link: link) }
        }
    }

    private var statusColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(session.phase.label)
                .font(.system(size: 11))
                .foregroundStyle(session.phase.textColor)
                .lineLimit(1)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.2), value: session.phase)
            HStack(spacing: 5) {
                if let tokens {
                    Text("\(TurnDiffSummary.compactCount(tokens)) tokens")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Theme.textTertiary)
                        .panelHint("Tokens used, without cached input")
                }
                AgeText(since: session.lastEventAt)
            }
        }
        .fixedSize()
    }
}

/// The running tool's name in a small mono chip, as Claude Code names it (`Bash`, `Edit`).
struct ToolTagChip: View {
    let tool: String

    var body: some View {
        CappedWidth(maxWidth: 110) {
            Text(verbatim: Self.displayName(tool))
                .font(.system(size: 10, weight: .medium).monospaced())
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Theme.surfaceControl)
                )
        }
        // Above the row title's priority: the chip takes its width, at most 110, first.
        .layoutPriority(2)
        .accessibilityLabel("using \(Self.displayName(tool))")
    }

    /// `mcp__github__create_issue` reads as `create_issue`.
    static func displayName(_ tool: String) -> String {
        guard tool.hasPrefix("mcp__"), let range = tool.range(of: "__", options: .backwards)
        else { return tool }
        let name = tool[range.upperBound...]
        return name.isEmpty ? tool : String(name)
    }
}
