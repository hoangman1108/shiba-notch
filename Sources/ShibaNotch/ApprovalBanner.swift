import NotchCore
import SwiftUI

/// The slim strip under the notch for the oldest pending approval. Answering here never opens
/// the full panel; "…" does, with this approval as its first card. No keyboard shortcuts: the
/// banner never takes key status from the user's app, so they could not fire. The hot-key panel
/// keeps Command-Return and Command-Delete.
struct ApprovalBanner: View {
    let approval: PendingApproval
    let waitingCount: Int
    let decide: (UUID, ApprovalDecision) -> Void
    let onOpen: () -> Void

    private var project: String { URL(fileURLWithPath: approval.cwd).lastPathComponent }
    private var othersCount: Int { max(0, waitingCount - 1) }

    var body: some View {
        Group {
            if let question = approval.question {
                QuestionBannerContent(
                    approval: approval,
                    question: question,
                    othersCount: othersCount,
                    decide: decide,
                    onOpen: onOpen
                )
            } else {
                permissionContent
            }
        }
        .padding(.horizontal, 14)
        .frame(height: NotchGeometry.bannerContentHeight(isQuestion: approval.question != nil))
    }

    private var permissionContent: some View {
        HStack(spacing: 10) {
            ToolTile(toolName: approval.toolName)
            VStack(alignment: .leading, spacing: 2) {
                titleLine
                commandLine
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CountdownRing(createdAt: approval.createdAt, deadline: approval.deadline)
            moreButton
            denyButton
            allowButton
        }
    }

    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(ApprovalFormatter.prompt(toolName: approval.toolName))
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
            Text(project)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
            if othersCount > 0 {
                Text("+\(othersCount)")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.statusAttention)
                    .fixedSize()
                    .accessibilityLabel("\(othersCount) more waiting")
            }
        }
    }

    private var commandLine: some View {
        Text(verbatim: approval.toolName == "Bash" ? "$ \(approval.summary)" : approval.summary)
            .font(.system(size: 11).monospaced())
            .foregroundStyle(Theme.textCode)
            .lineLimit(1)
            .truncationMode(.tail)
            .help(approval.summary)
    }

    private var moreButton: some View {
        Button(action: onOpen) {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .help("Show everything waiting")
        .accessibilityLabel("Show everything waiting")
    }

    private var allowButton: some View {
        Button("Allow") { decide(approval.id, .allow) }
            .buttonStyle(ActionButtonStyle(fill: Theme.actionApprove))
            .accessibilityLabel("Allow \(approval.toolName) in \(project)")
    }

    private var denyButton: some View {
        Button("Deny") { decide(approval.id, .deny) }
            .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            .accessibilityLabel("Deny \(approval.toolName) in \(project)")
    }
}
