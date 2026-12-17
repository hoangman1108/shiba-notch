import NotchCore
import SwiftUI

/// One chip per option. "In app" hands the question back so Claude Code shows its own prompt,
/// which is also where a typed "Other" answer goes.
struct QuestionChips: View {
    let approval: PendingApproval
    let question: AskedQuestion
    let decide: (UUID, ApprovalDecision) -> Void

    private var project: String { URL(fileURLWithPath: approval.cwd).lastPathComponent }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { chips }
            VStack(alignment: .leading, spacing: 6) { chips }
        }
    }

    @ViewBuilder private var chips: some View {
        ForEach(question.options, id: \.self) { label in
            Button(label) { decide(approval.id, .answer(label)) }
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                .lineLimit(1)
                .accessibilityLabel("Answer \(label) in \(project)")
        }
        inAppButton
    }

    private var inAppButton: some View {
        Button("In app") { decide(approval.id, .passthrough) }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 6)
            .help("Answer in Claude instead")
            .accessibilityLabel("Answer in Claude instead")
    }
}

/// The banner body for a waiting question. Chips that do not fit on the strip fall back to
/// one button that opens the panel, where the question card wraps them.
struct QuestionBannerContent: View {
    let approval: PendingApproval
    let question: AskedQuestion
    let othersCount: Int
    let decide: (UUID, ApprovalDecision) -> Void
    let onOpen: () -> Void

    private var project: String { URL(fileURLWithPath: approval.cwd).lastPathComponent }

    var body: some View {
        HStack(spacing: 10) {
            ToolTile(toolName: approval.toolName)
            VStack(alignment: .leading, spacing: 2) {
                titleLine
                Text(verbatim: question.question)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textCode)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(question.question)
            }
            .frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
            CountdownRing(createdAt: approval.createdAt, deadline: approval.deadline)
            // Sized first, so the chips get every point the question text can spare.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    QuestionChips(approval: approval, question: question, decide: decide)
                        .fixedSize()
                }
                Button("Answer", action: onOpen)
                    .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                    .help("Show the question")
            }
            .layoutPriority(1)
        }
    }

    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Claude asks")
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
}

/// The panel card for a waiting question: the full question text and its chips.
struct QuestionRow: View {
    let approval: PendingApproval
    let question: AskedQuestion
    let decide: (UUID, ApprovalDecision) -> Void

    private var project: String { URL(fileURLWithPath: approval.cwd).lastPathComponent }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                ToolTile(toolName: approval.toolName)
                VStack(alignment: .leading, spacing: 0) {
                    Text(project)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text(question.header ?? "Question")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                CountdownRing(createdAt: approval.createdAt, deadline: approval.deadline)
            }
            Text(verbatim: question.question)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            QuestionChips(approval: approval, question: question, decide: decide)
        }
        .padding(8)
        .background(CardBackground())
    }
}
