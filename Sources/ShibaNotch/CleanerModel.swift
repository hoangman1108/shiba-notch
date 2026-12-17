import Foundation
import NotchCore
import Observation

enum PanelTab: Hashable {
    case now
    case cleaner
}

/// What the confirmation card is asking about. Detached removal has two steps: the commit list,
/// then the final confirm (with the typed name when any commit exists only there).
enum CleanerConfirmation: Equatable {
    case removeWorktree(WorktreeRow)
    case detachedCommits(DetachedReview)
    case detachedFinal(DetachedReview)
    case dropNodeModules(WorktreeRow)
    case cleanCache(CacheEntry)
}

enum CleanerSelection: Hashable {
    case worktree(String)
    case cache(String)
}

/// Measured size per path; a key with a nil value means du ran and could not size it.
typealias UsageMap = [String: DiskUsage?]

@MainActor
@Observable
final class CleanerModel {
    var tab: PanelTab = .now
    var selection: CleanerSelection?
    private(set) var repos: [RepoScan] = []
    private(set) var usage: UsageMap = [:]
    private(set) var cacheUsage: UsageMap = [:]
    private(set) var isScanning = false
    private(set) var hasScanned = false
    private(set) var confirmation: CleanerConfirmation?
    private(set) var isWorking = false
    private(set) var actionError: String?
    let caches: [CacheEntry]

    @ObservationIgnored var sessionPaths: () -> [String] = { [] }
    @ObservationIgnored var prLookup: () -> PRLookup? = { nil }
    /// Keeps the panel open and able to take typing while a confirmation is up.
    @ObservationIgnored var onPin: (() -> Void)?

    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var cacheTask: Task<Void, Never>?
    // A cancelled scan can still deliver one buffered update; it must not land in the new one.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let home: String
    // du on a 7 G worktree and brew/pnpm cleanups outlast the 30 s default.
    @ObservationIgnored private let runner = ProcessRunner(
        timeout: .seconds(900), qualityOfService: .utility)
    @ObservationIgnored private let fileSystem = LocalFileSystem()

    init(home: String = FileManager.default.homeDirectoryForCurrentUser.path) {
        self.home = home
        caches = CacheCatalog.entries(home: home)
    }

    private var scanner: WorktreeScanner {
        WorktreeScanner(runner: runner, fileSystem: fileSystem, prLookup: prLookup())
    }

    private var cleaner: Cleaner {
        Cleaner(runner: runner, fileSystem: fileSystem, scanner: scanner, home: home)
    }

    /// Scans run only here: on the first open of the tab and on Rescan.
    func tabOpened() {
        if !hasScanned { rescan() }
    }

    func rescan() {
        scanTask?.cancel()
        cacheTask?.cancel()
        hasScanned = true
        isScanning = true
        actionError = nil
        repos = []
        selection = nil
        usage = [:]
        cacheUsage = [:]
        generation += 1
        let current = generation
        let stream = scanner.scan(repos: loadRepos())
        scanTask = Task { [weak self] in
            for await update in stream where self?.generation == current {
                self?.apply(update)
            }
        }
        cacheTask = Task(priority: .utility) { [weak self, runner, caches] in
            for entry in caches {
                guard let path = entry.path, !Task.isCancelled else { continue }
                let measured = await DiskUsageProbe.measure(path, runner: runner)
                guard self?.generation == current else { return }
                self?.cacheUsage[entry.id] = measured
            }
        }
    }

    var selectedRow: WorktreeRow? {
        guard case let .worktree(path) = selection else { return nil }
        return allRows.first { $0.path == path }
    }

    var selectedCache: CacheEntry? {
        guard case let .cache(id) = selection else { return nil }
        return caches.first { $0.id == id }
    }

    /// Biggest first once every size is in; scan order until then so tiles do not jump.
    func ordered(_ rows: [WorktreeRow]) -> [WorktreeRow] {
        guard !isScanning else { return rows }
        return rows.sorted { kilobytes($0) > kilobytes($1) }
    }

    func kilobytes(_ row: WorktreeRow) -> Int64 {
        (usage[row.path] ?? nil)?.kilobytes ?? 0
    }

    /// What Remove would free across every worktree that is safe right now.
    var safeKilobytes: Int64 {
        allRows.filter { verdict(for: $0).isSafe }.map(kilobytes).reduce(0, +)
    }

    private var allRows: [WorktreeRow] {
        repos.flatMap { scan -> [WorktreeRow] in
            if case let .scanned(rows) = scan.status { return rows }
            return []
        }
    }

    func isInUse(_ row: WorktreeRow) -> Bool {
        WorktreeUsage.isInUse(row.path, sessionPaths: sessionPaths(), fileSystem: fileSystem)
    }

    func verdict(for row: WorktreeRow) -> WorktreeVerdict {
        WorktreeSafety.verdict(for: row, inUse: isInUse(row))
    }

    func ask(_ request: CleanerConfirmation) {
        actionError = nil
        confirmation = request
        onPin?()
    }

    /// Step one of a detached removal reads the commits before anything is shown.
    func askRemoveDetached(_ row: WorktreeRow) {
        perform { cleaner in
            let review = try await cleaner.reviewDetached(row)
            self.ask(.detachedCommits(review))
        }
    }

    /// A running action cannot be called back once git or the tool has started, so the card
    /// stays until it finishes rather than pretending to stop it.
    func cancel() {
        guard !isWorking else { return }
        confirmation = nil
    }

    func confirm(typedName: String) {
        guard let request = confirmation else { return }
        if case let .detachedCommits(review) = request {
            confirmation = .detachedFinal(review)
            return
        }
        let paths = sessionPaths()
        perform { cleaner in
            try await self.run(request, cleaner: cleaner, typedName: typedName, paths: paths)
            self.confirmation = nil
        }
    }

    private func run(
        _ request: CleanerConfirmation, cleaner: Cleaner, typedName: String, paths: [String]
    ) async throws {
        switch request {
        case let .removeWorktree(row):
            try await cleaner.removeWorktree(row, sessionPaths: paths)
            drop(row)
        case let .detachedFinal(review):
            try await cleaner.removeDetached(review, typedName: typedName, sessionPaths: paths)
            drop(review.row)
        case let .dropNodeModules(row):
            try cleaner.dropNodeModules(row, sessionPaths: paths)
            usage[row.path] = await DiskUsageProbe.measure(row.path, runner: runner)
        case let .cleanCache(entry):
            try await cleaner.clean(entry)
            if let path = entry.path {
                cacheUsage[entry.id] = await DiskUsageProbe.measure(path, runner: runner)
            }
        case .detachedCommits:
            break
        }
    }

    private func perform(_ work: @escaping (Cleaner) async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        actionError = nil
        let cleaner = cleaner
        Task {
            do {
                try await work(cleaner)
            } catch {
                actionError = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func apply(_ update: ScanUpdate) {
        switch update {
        case let .repo(scan): repos.append(scan)
        case let .usage(path, measured): usage[path] = measured
        case .finished: isScanning = false
        }
    }

    private func drop(_ row: WorktreeRow) {
        repos = repos.map { scan in
            guard scan.repo == row.repo, case let .scanned(rows) = scan.status else { return scan }
            return RepoScan(repo: scan.repo, status: .scanned(rows.filter { $0.id != row.id }))
        }
        usage[row.path] = nil
        if selection == .worktree(row.path) { selection = nil }
    }

    private func loadRepos() -> [RepoEntry] {
        do {
            let text = try String(contentsOf: ReposConf.defaultURL, encoding: .utf8)
            return ReposConf.parse(text, home: home)
        } catch {
            actionError = "Could not read \(ReposConf.defaultURL.path): "
                + error.localizedDescription
            return []
        }
    }
}
