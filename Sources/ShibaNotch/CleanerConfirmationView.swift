import NotchCore
import SwiftUI

/// The confirmation every Cleaner action goes through. It names the exact path, its size, and
/// whether the deletion is permanent or a move to the Trash.
struct CleanerConfirmationCard: View {
    let request: CleanerConfirmation
    let model: CleanerModel
    @State private var typedName = ""
    @FocusState private var nameFocused: Bool

    private static let maxCommitLines = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(target)
                .font(.system(size: 11).monospaced())
                .foregroundStyle(Theme.textCode)
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.surfaceCode))
            Text(consequence)
                .font(.caption)
                .foregroundStyle(isPermanent ? Theme.statusDangerText : Theme.textSecondary)
            commits
            nameField
            buttons
        }
        .padding(8)
        .background(CardBackground())
        .onKeyPress(.escape) {
            model.cancel()
            return .handled
        }
    }

    @ViewBuilder private var commits: some View {
        if case let .detachedCommits(review) = request {
            if review.orphanCommits.isEmpty {
                Text("Every commit of this HEAD is on a branch or a remote.")
                    .font(.caption).foregroundStyle(Theme.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Commits only this HEAD has:").font(.caption)
                    ForEach(review.orphanCommits.prefix(Self.maxCommitLines), id: \.self) {
                        Text($0).font(.system(size: 11).monospaced())
                            .foregroundStyle(Theme.textCode).lineLimit(1)
                    }
                    let more = review.orphanCommits.count - Self.maxCommitLines
                    if more > 0 {
                        Text("and \(more) more").font(.caption2)
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
            }
        }
    }

    @ViewBuilder private var nameField: some View {
        if case let .detachedFinal(review) = request, review.needsTypedName {
            Text("Type \(review.row.name) to confirm. Its \(review.orphanCommits.count) "
                + "unique commits are lost.")
                .font(.caption)
            TextField(review.row.name, text: $typedName)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11).monospaced())
                .focused($nameFocused)
                .onAppear { nameFocused = true }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Spacer()
            if model.isWorking { ProgressView().controlSize(.mini) }
            Button("Cancel") { model.cancel() }
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                .disabled(model.isWorking)
            Button(confirmLabel) { model.confirm(typedName: typedName) }
                .buttonStyle(ActionButtonStyle(
                    fill: isPermanent ? Theme.actionDestructive : Theme.surfaceControl))
                .disabled(!canConfirm || model.isWorking)
        }
    }

    private var canConfirm: Bool {
        guard case let .detachedFinal(review) = request, review.needsTypedName else { return true }
        return typedName == review.row.name
    }

    private var title: String {
        switch request {
        case let .removeWorktree(row): "Remove worktree \(row.name)?"
        case let .detachedCommits(review): "Detached HEAD in \(review.row.name)"
        case let .detachedFinal(review): "Remove worktree \(review.row.name)?"
        case .dropNodeModules: "Move node_modules to the Trash?"
        case let .cleanCache(entry): "Clean \(entry.title)?"
        }
    }

    private var target: String {
        switch request {
        case let .removeWorktree(row): "\(row.path)  (\(size(row.path)))"
        case let .detachedCommits(review), let .detachedFinal(review):
            "\(review.row.path)  (\(size(review.row.path)))"
        case let .dropNodeModules(row):
            "\(row.path)/node_modules  (\(nodeModulesSize(row.path)))"
        case let .cleanCache(entry): cacheTarget(entry)
        }
    }

    private var consequence: String {
        switch request {
        case .removeWorktree, .detachedFinal:
            "Runs git worktree remove. Permanent: the folder is deleted, not moved to the "
                + "Trash. Git refuses tracked or untracked changes, but gitignored files "
                + "such as .env go with it."
        case .detachedCommits:
            "Step 1 of 2. No branch points at this HEAD."
        case .dropNodeModules:
            "Goes to the Trash. pnpm install brings it back."
        case let .cleanCache(entry):
            switch entry.action {
            case let .command(command):
                "Runs \(command.display). Permanent: the tool deletes what it prunes; "
                    + "nothing goes to the Trash."
            case .trashContents, .reportOnly:
                "Everything inside goes to the Trash. The folder itself stays."
            }
        }
    }

    private var isPermanent: Bool {
        switch request {
        case .removeWorktree, .detachedFinal: true
        case .detachedCommits, .dropNodeModules: false
        case let .cleanCache(entry):
            if case .command = entry.action { true } else { false }
        }
    }

    private var confirmLabel: String {
        switch request {
        case .removeWorktree, .detachedFinal: "Remove permanently"
        case .detachedCommits: "Continue"
        case .dropNodeModules: "Move to Trash"
        case let .cleanCache(entry):
            if case .command = entry.action { "Run" } else { "Move to Trash" }
        }
    }

    private func cacheTarget(_ entry: CacheEntry) -> String {
        guard let path = entry.path else {
            return "Simulators whose runtime is no longer installed"
        }
        let measured = model.cacheUsage[entry.id].flatMap { $0 }
        return "\(path)  (\(SizeText.of(measured)))"
    }

    private func size(_ path: String) -> String {
        SizeText.of(model.usage[path].flatMap { $0 })
    }

    private func nodeModulesSize(_ path: String) -> String {
        let kilobytes = model.usage[path].flatMap { $0 }?.nodeModulesKilobytes
        return kilobytes.map(SizeText.format(kilobytes:)) ?? "?"
    }
}
