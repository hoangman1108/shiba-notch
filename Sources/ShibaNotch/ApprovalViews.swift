import NotchCore
import SwiftUI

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
            SectionHeader(title: "Needs you", count: approvals.count)
            ForEach(approvals) { approval in
                Group {
                    if let question = approval.question {
                        QuestionRow(approval: approval, question: question, decide: decide)
                    } else {
                        let isFirst = approval.id == firstPermissionID
                        ApprovalRow(approval: approval, isFirst: isFirst, decide: decide)
                    }
                }
                .transition(reduceMotion ? .opacity : Self.rowTransition)
            }
        }
        .animation(.easeOut(duration: 0.2), value: approvals.map(\.id))
    }

    /// Command-Return and Command-Delete go to the first permission card; questions take none.
    private var firstPermissionID: UUID? {
        approvals.first { $0.question == nil }?.id
    }
}

struct ApprovalRow: View {
    let approval: PendingApproval
    let isFirst: Bool
    let decide: (UUID, ApprovalDecision) -> Void

    private var project: String { URL(fileURLWithPath: approval.cwd).lastPathComponent }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            codeBlock
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                denyButton
                allowButton
            }
        }
        .padding(8)
        .background(CardBackground())
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            ToolTile(toolName: approval.toolName)
            VStack(alignment: .leading, spacing: 0) {
                Text(project)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(approval.toolName)
                    .font(.system(size: 10).monospaced())
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            CountdownRing(createdAt: approval.createdAt, deadline: approval.deadline)
        }
    }

    private var codeBlock: some View {
        commandText
            .font(.system(size: 11).monospaced())
            .foregroundStyle(Theme.textCode)
            .lineLimit(3)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.surfaceCode)
            )
    }

    private var commandText: Text {
        guard approval.toolName == "Bash" else { return Text(verbatim: approval.summary) }
        let prompt = Text(verbatim: "$ ").foregroundStyle(Theme.textTertiary)
        return Text("\(prompt)\(Text(verbatim: approval.summary))")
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
