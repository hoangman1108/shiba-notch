#if DEBUG
import AppKit
import NotchCore
import SwiftUI

/// Measures what a fixed burst of hook events costs this process and the git processes it
/// starts, for `scripts/perf-replay-hooks.sh`. Events arrive through a real hook server on a
/// scratch socket, so the installed copy keeps its own.
@MainActor
enum PerfReplay {
    static let flag = "--perf-replay"
    private static let settleSeconds: TimeInterval = 3
    private static var finish: (any DispatchSourceSignal)?

    /// Prints "ready" once it listens; SIGTERM then ends the measurement and prints the report.
    static func run(mode: String, socketURL: URL) {
        guard mode == "closed" || mode == "open" else {
            PerfProbe.fail("unknown mode \(mode); expected closed or open")
        }
        let model = AppModel()
        let scratch = socketURL.deletingLastPathComponent()
        model.turnDiffs = TurnDiffTracker(temporaryDirectory: scratch)
        model.turnCaptures = TurnCaptures(temporaryDirectory: scratch)
        let layout = NotchLayout()
        layout.mode = mode == "open" ? .expanded : .collapsed
        let root = NotchRootView(
            model: model, layout: layout, onCollapse: {}, onOpenApprovals: {}, onOpenSessions: {},
            onShowChanges: { _ in })
        let panel = PerfProbe.show(root) { layout.geometry = $0 }
        let server: HookServer
        do {
            server = try model.startReplayServer(at: socketURL)
        } catch {
            PerfProbe.fail("could not listen on \(socketURL.path): \(error)")
        }
        Task {
            await PerfProbe.pause(settleSeconds)
            let start = Cost.now()
            onTerminate {
                await PerfProbe.pause(settleSeconds)
                report(from: start, to: Cost.now(), model: model, panel: panel)
                server.stop()
                exit(0)
            }
            print("ready")
            fflush(stdout)
        }
        NSApplication.shared.run()
    }

    private struct Cost {
        let app: Double
        let instructions: UInt64
        let children: Double
        let footprint: UInt64

        @MainActor static func now() -> Cost {
            let usage = PerfProbe.usage()
            var reaped = rusage()
            guard getrusage(RUSAGE_CHILDREN, &reaped) == 0 else {
                PerfProbe.fail("getrusage failed: \(String(cString: strerror(errno)))")
            }
            return Cost(
                app: PerfProbe.cpuSeconds(usage), instructions: usage.ri_instructions,
                children: seconds(reaped.ru_utime) + seconds(reaped.ru_stime),
                footprint: usage.ri_phys_footprint)
        }

        private static func seconds(_ time: timeval) -> Double {
            Double(time.tv_sec) + Double(time.tv_usec) / 1e6
        }
    }

    private static func onTerminate(_ action: @escaping @MainActor () async -> Void) {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { Task { await action() } }
        source.resume()
        finish = source
    }

    private static func report(from start: Cost, to end: Cost, model: AppModel, panel: NSPanel) {
        let app = (end.app - start.app) * 1000
        let children = (end.children - start.children) * 1000
        let sessions = model.sessions
        let diffs = sessions.compactMap { model.turnChanges[$0.id]?.diff }
        print("""
            {"total_cpu_ms": \(app + children), "app_cpu_ms": \(app), \
            "child_cpu_ms": \(children), \
            "minstructions": \(Double(end.instructions - start.instructions) / 1e6), \
            "footprint_mb": \(Double(end.footprint) / 1_048_576), \
            "sessions": \(sessions.count), \
            "titled": \(sessions.filter { $0.title != nil }.count), \
            "with_branch": \(sessions.filter { model.gitContexts[$0.cwd]?.branch != nil }.count), \
            "with_diff": \(diffs.filter { $0.summary.filesChanged == 1 }.count), \
            "diff_errors": \(model.turnDiffErrors.count), \
            "diffs_unfinished": \(model.readingTurnDiffs.count), \
            "window_visible": \(panel.occlusionState.contains(.visible))}
            """)
    }
}
#endif
