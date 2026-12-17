import AppKit
import NotchCore
import SwiftUI

struct ApprovalsSection: View {
    let approvals: [PendingApproval]
    let decide: (UUID, ApprovalDecision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Approvals", count: approvals.count)
            if approvals.isEmpty {
                EmptyRow(text: "Nothing waiting")
            }
            ForEach(Array(approvals.enumerated()), id: \.element.id) { index, approval in
                ApprovalRow(approval: approval, isFirst: index == 0, decide: decide)
            }
        }
    }
}

struct ApprovalRow: View {
    let approval: PendingApproval
    let isFirst: Bool
    let decide: (UUID, ApprovalDecision) -> Void

    private var project: String { URL(fileURLWithPath: approval.cwd).lastPathComponent }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(project).font(.subheadline.weight(.semibold))
                    Text(approval.toolName).font(.caption.monospaced()).foregroundStyle(.orange)
                    Spacer(minLength: 0)
                    countdown
                }
                Text(approval.summary)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .textSelection(.enabled)
            }
            buttons
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.08)))
    }

    private var countdown: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(0, Int(approval.deadline.timeIntervalSince(context.date).rounded()))
            Text("\(remaining)s")
                .font(.caption.monospacedDigit())
                .foregroundStyle(remaining <= 5 ? .red : .secondary)
                .accessibilityLabel("\(remaining) seconds left")
        }
    }

    private var buttons: some View {
        VStack(spacing: 6) {
            allowButton
            denyButton
        }
        .controlSize(.small)
    }

    @ViewBuilder private var allowButton: some View {
        let button = Button("Allow") { decide(approval.id, .allow) }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .accessibilityLabel("Allow \(approval.toolName) in \(project)")
        if isFirst {
            button.keyboardShortcut(.return, modifiers: .command)
        } else {
            button
        }
    }

    @ViewBuilder private var denyButton: some View {
        let button = Button("Deny") { decide(approval.id, .deny) }
            .buttonStyle(.bordered)
            .accessibilityLabel("Deny \(approval.toolName) in \(project)")
        if isFirst {
            button.keyboardShortcut(.delete, modifiers: .command)
        } else {
            button
        }
    }
}

struct SessionsSection: View {
    let sessions: [AgentSession]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "Sessions", count: sessions.count)
            if sessions.isEmpty {
                EmptyRow(text: "No Claude Code sessions")
            }
            ForEach(sessions) { session in
                SessionRow(session: session)
            }
        }
    }
}

struct SessionRow: View {
    let session: AgentSession

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            PhaseDot(phase: session.phase, size: 8)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(session.projectName).font(.subheadline.weight(.semibold))
                    Text(session.phase.label).font(.caption).foregroundStyle(session.phase.color)
                    Spacer(minLength: 0)
                    Text(session.lastEventAt, style: .relative)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if let message = session.lastMessage, !message.isEmpty {
                    Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct PullRequestsSection: View {
    let prs: [PullRequest]

    private static let roleOrder: [PRRole] = [.authored, .reviewRequested, .watchedRepo]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "Pull requests", count: prs.count)
            if prs.isEmpty {
                EmptyRow(text: "No open pull requests")
            }
            ForEach(Self.roleOrder, id: \.self) { role in
                let group = prs.filter { $0.role == role }
                if !group.isEmpty {
                    Text(role.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(group) { pr in
                        PullRequestRow(pr: pr)
                    }
                }
            }
        }
    }
}

struct PullRequestRow: View {
    let pr: PullRequest

    var body: some View {
        Button {
            NSWorkspace.shared.open(pr.url)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: pr.ciState.symbol)
                    .foregroundStyle(pr.ciState.color)
                    .accessibilityLabel(pr.ciState.label)
                Text(pr.title).lineLimit(1)
                if pr.isDraft {
                    Text("Draft")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(.white.opacity(0.15)))
                }
                Spacer(minLength: 0)
                Text(pr.id).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
            }
            .font(.caption)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        case .none: .gray
        case .pending: .yellow
        case .passing: .green
        case .failing: .red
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
