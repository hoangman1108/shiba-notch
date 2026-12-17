import AppKit
import NotchCore
import SwiftUI

/// Approvals are pinned above the scrolling details so a time-limited Allow/Deny is never
/// scrolled out of view. The panel reports its content height so the shape can hug it.
struct ExpandedNotchView: View {
    let model: AppModel
    let notchHeight: CGFloat
    let maxHeight: CGFloat
    let onHeightChange: (CGFloat) -> Void

    @State private var approvalsHeight: CGFloat = 0
    @State private var detailsHeight: CGFloat = 0

    private static let maxApprovalsHeight: CGFloat = 240
    private static let separatorHeight: CGFloat = 1
    private static let fadeHeight: CGFloat = 24
    private static let horizontalInset: CGFloat = 12

    private var hasApprovals: Bool { !model.approvals.isEmpty }

    private var approvalsVisibleHeight: CGFloat {
        hasApprovals ? min(approvalsHeight, Self.maxApprovalsHeight) + Self.separatorHeight : 0
    }

    private var detailsVisibleHeight: CGFloat {
        let room = maxHeight - notchHeight - approvalsVisibleHeight
        return max(0, min(detailsHeight, room))
    }

    private var detailsOverflow: Bool { detailsHeight > detailsVisibleHeight + 0.5 }

    private var isMeasured: Bool { detailsHeight > 0 && (!hasApprovals || approvalsHeight > 0) }

    private var panelHeight: CGFloat {
        notchHeight + approvalsVisibleHeight + detailsVisibleHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: notchHeight)
            if hasApprovals {
                approvals
                Theme.separator
                    .frame(height: Self.separatorHeight)
                    .padding(.horizontal, Self.horizontalInset + 8)
            }
            details
        }
        .frame(height: panelHeight, alignment: .top)
        .onChange(of: panelHeight) { _, height in
            // State starts at 0 on every expand; reporting before measuring would aim the
            // shape at the bare notch height mid-expand.
            if isMeasured { onHeightChange(height) }
        }
    }

    private var approvals: some View {
        ScrollView {
            ApprovalsSection(approvals: model.approvals) { id, decision in
                model.decide(id: id, decision: decision)
            }
            .padding(.horizontal, Self.horizontalInset)
            .padding(.vertical, 12)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { approvalsHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(approvalsHeight, Self.maxApprovalsHeight))
    }

    private var details: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                banners
                SessionsSection(sessions: model.sessions, links: model.sessionLinks)
                PullRequestsSection(prs: model.prs)
            }
            .padding(.horizontal, Self.horizontalInset)
            .padding(.top, 12)
            .padding(.bottom, detailsOverflow ? Self.fadeHeight : 16)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { detailsHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .mask { fadeMask }
        .frame(height: detailsVisibleHeight)
    }

    /// A bottom fade tells the user more rows sit below the edge.
    private var fadeMask: some View {
        VStack(spacing: 0) {
            Rectangle()
            if detailsOverflow {
                Rectangle().fill(Theme.fadeMask).frame(height: Self.fadeHeight)
            }
        }
    }

    @ViewBuilder private var banners: some View {
        if let error = model.configError { ErrorBanner(text: error) }
        if let error = model.hotKeyError { ErrorBanner(text: error) }
        if let error = model.prError { ErrorBanner(text: error) }
    }
}

struct ErrorBanner: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(Theme.statusWarning)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CardBackground(fill: Theme.statusWarningFill))
    }
}

/// Radius 14 with 8 padding keeps 6pt controls concentric, and 14 + 12 panel inset meets the
/// panel's 26pt bottom corners.
struct CardBackground: View {
    var fill = Theme.surfaceCard

    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(fill)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.surfaceCardRing, lineWidth: 1)
            )
    }
}

struct SectionHeader: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline)
            Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

struct EmptyRow: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 8)
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Filled pill for Allow/Deny; radius 6 sits concentric inside the 14pt card's 8pt padding.
struct ActionButtonStyle: ButtonStyle {
    let fill: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.actionLabel)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minWidth: 64)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill))
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct ApprovalsSection: View {
    let approvals: [PendingApproval]
    let decide: (UUID, ApprovalDecision) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let rowTransition = AnyTransition.asymmetric(
        insertion: .opacity
            .combined(with: .offset(y: -8))
            .combined(with: .scale(scale: 0.96, anchor: .top)),
        removal: .opacity.combined(with: .offset(y: -4))
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Approvals", count: approvals.count)
            ForEach(Array(approvals.enumerated()), id: \.element.id) { index, approval in
                ApprovalRow(approval: approval, isFirst: index == 0, decide: decide)
                    .transition(reduceMotion ? .opacity : Self.rowTransition)
            }
        }
        .animation(.easeOut(duration: 0.2), value: approvals.map(\.id))
    }
}

struct ApprovalRow: View {
    let approval: PendingApproval
    let isFirst: Bool
    let decide: (UUID, ApprovalDecision) -> Void

    private var project: String { URL(fileURLWithPath: approval.cwd).lastPathComponent }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(project)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .layoutPriority(1)
                Text(approval.toolName)
                    .font(.caption.monospaced())
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                countdown.fixedSize()
            }
            Text(approval.summary)
                .font(.caption.monospaced())
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(3)
                .textSelection(.enabled)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                denyButton
                allowButton
            }
        }
        .padding(8)
        .background(CardBackground())
    }

    /// Only the countdown redraws each second, not the card or the panel.
    private var countdown: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(0, Int(approval.deadline.timeIntervalSince(context.date).rounded()))
            Text("\(remaining)s")
                .font(.caption.monospacedDigit())
                .foregroundStyle(remaining <= 5 ? Theme.statusDangerText : Theme.textSecondary)
                .accessibilityLabel("\(remaining) seconds left")
        }
    }

    /// Only the first card's Allow is filled: it is the one Cmd+Return answers.
    @ViewBuilder private var allowButton: some View {
        let fill = isFirst ? Theme.actionApprove : Theme.surfaceControl
        let button = Button("Allow") { decide(approval.id, .allow) }
            .buttonStyle(ActionButtonStyle(fill: fill))
            .accessibilityLabel("Allow \(approval.toolName) in \(project)")
        if isFirst {
            button.keyboardShortcut(.return, modifiers: .command).help("Allow (Command-Return)")
        } else {
            button
        }
    }

    @ViewBuilder private var denyButton: some View {
        let button = Button("Deny") { decide(approval.id, .deny) }
            .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            .accessibilityLabel("Deny \(approval.toolName) in \(project)")
        if isFirst {
            button.keyboardShortcut(.delete, modifiers: .command).help("Deny (Command-Delete)")
        } else {
            button
        }
    }
}

struct SessionsSection: View {
    let sessions: [AgentSession]
    var links: [String: SessionLink] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let rowTransition = AnyTransition.asymmetric(
        insertion: .opacity,
        removal: .opacity.combined(with: .offset(y: -4))
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionHeader(title: "Sessions", count: sessions.count)
            if sessions.isEmpty {
                EmptyRow(text: "No Claude Code sessions")
            }
            ForEach(sessions) { session in
                SessionRow(session: session, link: links[session.id])
                    .transition(reduceMotion ? .opacity : Self.rowTransition)
            }
        }
        .animation(.easeOut(duration: 0.2), value: sessions.map(\.id))
    }
}

/// Leading glyph column shared with PR rows, so row titles in both sections start on one edge.
private let glyphColumnWidth: CGFloat = 14

struct SessionRow: View {
    let session: AgentSession
    var link: SessionLink?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            PhaseDot(phase: session.phase, size: 8)
                .frame(width: glyphColumnWidth)
                // A circle has no baseline; lift its center to the title's x-height.
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(session.projectName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .layoutPriority(1)
                    Text(session.phase.label)
                        .font(.caption)
                        .foregroundStyle(session.phase.textColor)
                        .lineLimit(1)
                        .fixedSize()
                    Spacer(minLength: 8)
                    Text(session.lastEventAt, style: .relative)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                if let link { SessionPRLine(link: link) }
                if let message = session.lastMessage, !message.isEmpty {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct PullRequestsSection: View {
    let prs: [PullRequest]

    private static let roleOrder: [PRRole] = [.authored, .reviewRequested, .watchedRepo]

    private var groups: [(role: PRRole, prs: [PullRequest])] {
        Self.roleOrder.compactMap { role in
            let group = prs.filter { $0.role == role }
            return group.isEmpty ? nil : (role, group)
        }
    }

    /// Lazy because watched repos can list many open PRs.
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            SectionHeader(title: "Pull requests", count: prs.count)
            if prs.isEmpty {
                EmptyRow(text: "No open pull requests")
            }
            ForEach(Array(groups.enumerated()), id: \.element.role) { index, group in
                Text(group.role.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.top, index == 0 ? 0 : 12)
                    .padding(.bottom, 2)
                ForEach(group.prs) { pr in
                    PullRequestRow(pr: pr)
                }
            }
        }
    }
}

struct PullRequestRow: View {
    let pr: PullRequest
    @State private var isHovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(pr.url)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: pr.ciState.symbol)
                    .foregroundStyle(pr.ciState.color)
                    .contentTransition(.symbolEffect(.replace))
                    .animation(.spring(duration: 0.3, bounce: 0), value: pr.ciState)
                    .frame(width: glyphColumnWidth)
                    .accessibilityLabel(pr.ciState.label)
                Text(pr.title).lineLimit(1).layoutPriority(1)
                if pr.isDraft {
                    Text("Draft")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.surfaceBadge))
                        .fixedSize()
                }
                Spacer(minLength: 8)
                Text(pr.id)
                    .font(.caption.monospaced())
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.head)
                Image(systemName: "arrow.up.right")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .opacity(isHovering ? 1 : 0)
            }
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovering ? Theme.surfaceHover : Theme.surfaceNone)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .onHover { isHovering = $0 }
        .pointerStyle(.link)
        .help(pr.title)
        .accessibilityLabel("Open \(pr.id): \(pr.title)")
    }
}

extension PRRole {
    var title: String {
        switch self {
        case .authored: "Mine"
        case .reviewRequested: "Review requested"
        case .watchedRepo: "Watched repos"
        }
    }
}

extension CIState {
    var symbol: String {
        switch self {
        case .none: "circle.dotted"
        case .pending: "clock.fill"
        case .passing: "checkmark.circle.fill"
        case .failing: "xmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .none, .pending: Theme.statusNeutral
        case .passing: Theme.statusSuccess
        case .failing: Theme.statusDanger
        }
    }

    var label: String {
        switch self {
        case .none: "No CI"
        case .pending: "CI running"
        case .passing: "CI passing"
        case .failing: "CI failing"
        }
    }
}
