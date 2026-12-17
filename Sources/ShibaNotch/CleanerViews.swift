import NotchCore
import SwiftUI

enum SizeText {
    static func of(_ usage: DiskUsage?) -> String {
        usage.map { format(kilobytes: $0.kilobytes) } ?? "?"
    }

    static func format(kilobytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: kilobytes * 1024, countStyle: .file)
    }
}

/// Now / Cleaner switch. A pending approval pins the panel to Now, so the switch is disabled.
struct PanelTabBar: View {
    @Binding var selection: PanelTab
    let isLocked: Bool

    var body: some View {
        HStack(spacing: 4) {
            tab("Now", .now)
            tab("Cleaner", .cleaner)
            Spacer()
        }
        .padding(.horizontal, 8)
        .disabled(isLocked)
        .help(isLocked ? "Answer the pending approval first" : "")
    }

    private func tab(_ title: String, _ value: PanelTab) -> some View {
        let isSelected = (isLocked ? .now : selection) == value
        return Button(title) { selection = value }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(Capsule().fill(isSelected ? Theme.surfaceControl : Theme.surfaceNone))
            .contentShape(Capsule())
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct CleanerSection: View {
    let model: CleanerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let error = model.actionError { ErrorBanner(text: error) }
            if let request = model.confirmation {
                CleanerConfirmationCard(request: request, model: model)
            } else {
                WorktreesList(model: model)
                CachesList(model: model)
            }
        }
        .onAppear { model.tabOpened() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Disk").font(.headline)
            if model.isScanning {
                ProgressView().controlSize(.mini)
                Text("Scanning").font(.caption).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button("Rescan") { model.rescan() }
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                .disabled(model.isWorking || model.confirmation != nil)
        }
        .padding(.horizontal, 8)
    }
}

private struct WorktreesList: View {
    let model: CleanerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.repos, id: \.repo) { scan in
                if case let .scanned(rows) = scan.status, !rows.isEmpty {
                    repoGroup(scan.repo, rows: rows)
                }
            }
            if !quietRepos.isEmpty {
                Text(quietRepos.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 8)
            }
        }
    }

    private func repoGroup(_ repo: RepoEntry, rows: [WorktreeRow]) -> some View {
        let total = rows.compactMap { model.usage[$0.path] ?? nil }.map(\.kilobytes).reduce(0, +)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(repo.name).font(.headline)
                Text("\(rows.count) worktrees · \(SizeText.format(kilobytes: total))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 8)
            .accessibilityAddTraits(.isHeader)
            ForEach(rows) { row in
                WorktreeRowView(
                    row: row, usage: model.usage[row.path], inUse: model.isInUse(row),
                    verdict: model.verdict(for: row), isBusy: model.isWorking, model: model)
            }
        }
    }

    /// Repos with nothing to show still get named, so a missing clone is visible.
    private var quietRepos: [String] {
        model.repos.compactMap { scan in
            switch scan.status {
            case let .scanned(rows) where rows.isEmpty: "\(scan.repo.name): no worktrees"
            case .scanned: nil
            case .missing: "\(scan.repo.name): not cloned"
            case .notGitRepo: "\(scan.repo.name): not a git repo"
            }
        }
    }
}

private struct WorktreeRowView: View {
    let row: WorktreeRow
    /// Outer nil: du has not answered yet.
    let usage: DiskUsage??
    let inUse: Bool
    let verdict: WorktreeVerdict
    let isBusy: Bool
    let model: CleanerModel

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                titleLine
                factsLine
                verdictLine
            }
            Spacer(minLength: 4)
            actions
        }
        .padding(8)
        .background(CardBackground())
    }

    private var titleLine: some View {
        HStack(spacing: 6) {
            Text(row.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text(sizeText).font(.system(size: 11).monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
            if let nodeModules = usage??.nodeModulesKilobytes {
                Text("node_modules \(SizeText.format(kilobytes: nodeModules))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .help(row.path)
    }

    private var factsLine: some View {
        HStack(spacing: 6) {
            Text(row.entry.branch ?? "detached \(row.entry.head?.prefix(7) ?? "")")
                .font(.caption2.monospaced())
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 5)
                .background(Capsule().fill(Theme.surfaceControl))
            if let date = row.lastCommitAt {
                Text(ShortAge.format(since: date, now: Date())).monospacedDigit()
            }
            Text(prText)
            if inUse {
                Text("in use").foregroundStyle(Theme.statusWorkingText)
            }
        }
        .font(.caption2)
        .foregroundStyle(Theme.textSecondary)
    }

    @ViewBuilder private var verdictLine: some View {
        switch verdict {
        case .safe:
            Text("Safe to remove").font(.caption2).foregroundStyle(Theme.statusSuccess)
        case let .kept(reasons):
            Text("Kept: " + reasons.map(\.label).joined(separator: ", "))
                .font(.caption2)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(2)
        }
    }

    private var actions: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if verdict.isSafe {
                Button("Remove") { model.ask(.removeWorktree(row)) }
                    .buttonStyle(ActionButtonStyle(fill: Theme.actionDestructive))
            } else if row.entry.branch == nil, !inUse, !row.entry.isLocked,
                !row.entry.isPrunable
            {
                Button("Remove…") { model.askRemoveDetached(row) }
                    .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            }
            if !inUse, (usage??.nodeModulesKilobytes ?? 0) > 0 {
                Button("Drop node_modules") { model.ask(.dropNodeModules(row)) }
                    .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            }
        }
        .disabled(isBusy)
    }

    private var sizeText: String {
        guard let usage else { return "measuring" }
        return SizeText.of(usage)
    }

    private var prText: String {
        switch row.pr {
        case let .open(pr): "#\(pr.number) open"
        case let .merged(pr): "#\(pr.number) merged"
        case let .closed(pr): "#\(pr.number) closed"
        case .none: "no PR"
        case .notApplicable: ""
        case .unknown: "PR ?"
        }
    }
}

private struct CachesList: View {
    let model: CleanerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionHeader(title: "Caches", count: model.caches.count)
            ForEach(model.caches) { entry in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(entry.title).font(.system(size: 12, weight: .semibold))
                            Text(size(entry)).font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(Theme.textSecondary)
                            Text(entry.safety.label).font(.caption2)
                                .foregroundStyle(entry.safety.color)
                        }
                        Text(entry.note).font(.caption2).foregroundStyle(Theme.textTertiary)
                    }
                    Spacer(minLength: 4)
                    if entry.action != .reportOnly {
                        Button("Clean") { model.ask(.cleanCache(entry)) }
                            .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                            .disabled(model.isWorking)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .help(entry.path ?? "")
            }
        }
    }

    private func size(_ entry: CacheEntry) -> String {
        guard entry.path != nil else { return "" }
        guard let measured = model.cacheUsage[entry.id] else {
            return model.hasScanned ? "measuring" : ""
        }
        return measured.map { SizeText.format(kilobytes: $0.kilobytes) } ?? "absent"
    }
}

extension CacheSafety {
    var label: String {
        switch self {
        case .safe: "safe"
        case .review: "review"
        case .neverTouch: "never touched"
        }
    }

    var color: Color {
        switch self {
        case .safe: Theme.statusSuccess
        case .review: Theme.statusWarning
        case .neverTouch: Theme.textTertiary
        }
    }
}
