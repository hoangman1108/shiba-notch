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
            if sessions.isEmpty {
                EmptyStateRow(
                    kind: .sleeping,
                    title: "No sessions",
                    subtitle: "Start Claude Code in a terminal and it shows up here."
                )
            }
            ForEach(sessions) { session in
                SessionRow(session: session, link: links[session.id])
                    .opensSession { onOpen(session.id) }
                    .transition(reduceMotion ? .opacity : Self.rowTransition)
            }
        }
        .animation(.easeOut(duration: 0.2), value: sessions.map(\.id))
    }
}

struct SessionRow: View {
    let session: AgentSession
    var link: SessionLink?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // True until told otherwise, so a missed first callback never freezes a visible ring.
    @State private var isOnScreen = true

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            SessionAvatar(phase: session.phase, isAnimating: !reduceMotion && isOnScreen)
                .frame(width: glyphColumnWidth, height: glyphColumnWidth)
            VStack(alignment: .leading, spacing: 1) {
                titleLine
                SessionMetaLine(link: link, lastEventAt: session.lastEventAt)
                if let detail = session.activity ?? session.lastMessage, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .onScrollVisibilityChange(threshold: 0.2) { isOnScreen = $0 }
        .accessibilityElement(children: .combine)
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
