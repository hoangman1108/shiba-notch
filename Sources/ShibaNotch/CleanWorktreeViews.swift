import NotchCore
import SwiftUI

/// Ended sessions whose worktree can go: PR merged, nothing unsaved. The reducer drops a
/// session at SessionEnd, so these cards stand in for it under the live ones.
struct ReadyToCleanSection: View {
    let model: AppModel

    private var cleaner: CleanerModel { model.cleaner }

    /// The Cleaner's card, here only when it is about one of these worktrees.
    private var confirmation: CleanerConfirmation? {
        guard case let .removeWorktree(row, _)? = cleaner.confirmation,
            model.endedWorktrees.contains(where: { $0.id == row.path })
        else { return nil }
        return cleaner.confirmation
    }

    var body: some View {
        let items = model.readyToClean
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CapsSectionHeader(title: "Ready to clean", count: items.count)
                if let error = cleaner.actionError { ErrorBanner(text: error) }
                if let confirmation {
                    CleanerConfirmationCard(request: confirmation, model: cleaner)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(items) { ended in
                            row(ended)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func row(_ ended: EndedWorktree) -> some View {
        if let freed = model.freedWorktrees[ended.id] {
            ReadyToCleanRow(ended: ended, detail: nil) {
                FreedLabel(usage: freed)
            }
        } else if let cleanable = model.cleanableWorktrees[ended.id] {
            ReadyToCleanRow(ended: ended, detail: "PR #\(cleanable.pr.number) merged") {
                Button("Clean worktree") { model.askCleanWorktree(cleanable) }
                    .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                    .disabled(cleaner.isWorking)
                    .help("Remove \(ended.git.worktreeRoot) after a confirmation")
            }
        }
    }
}

private struct ReadyToCleanRow<Trailing: View>: View {
    let ended: EndedWorktree
    let detail: String?
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: glyphColumnWidth, height: glyphColumnWidth)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Theme.surfaceControl))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: ended.projectName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .help(ended.git.worktreeRoot)
        .accessibilityElement(children: .contain)
    }

    private var subtitle: String {
        let branch = ended.git.branch ?? "detached"
        return [branch, detail].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct FreedLabel: View {
    let usage: DiskUsage?

    var body: some View {
        Label {
            Text(usage.map { "Freed \(SizeText.format(kilobytes: $0.kilobytes))" } ?? "Removed")
                .monospacedDigit()
        } icon: {
            Image(systemName: "checkmark")
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Theme.statusSuccess)
        .fixedSize()
    }
}
