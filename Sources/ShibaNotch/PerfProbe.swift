#if DEBUG
import AppKit
import Darwin
import NotchCore
import SwiftUI

/// Measures what one staged scene of the real notch views costs this process, for
/// `scripts/perf-probe.sh`. It never opens the hook socket or quits a running ShibaNotch.
@MainActor
enum PerfProbe {
    static let flag = "--perf-probe"
    private static let settleSeconds: TimeInterval = 3

    static func run(scene name: String, seconds: TimeInterval) {
        guard let scene = ShotScene(rawValue: name) else {
            let known = ShotScene.allCases.map(\.rawValue).joined(separator: ", ")
            fail("unknown scene \(name); expected one of \(known)")
        }
        Task {
            let panel = show(scene)
            await pause(settleSeconds)
            let start = usage()
            let began = Date()
            await pause(seconds)
            let elapsed = Date().timeIntervalSince(began)
            report(
                from: start, to: usage(), elapsed: elapsed,
                visible: panel.occlusionState.contains(.visible))
            exit(0)
        }
        NSApplication.shared.run()
    }

    private static func pause(_ seconds: TimeInterval) async {
        do {
            try await Task.sleep(for: .seconds(seconds))
        } catch {
            fail("interrupted: \(error)")
        }
    }

    private static func report(
        from start: rusage_info_v4, to end: rusage_info_v4, elapsed: TimeInterval, visible: Bool
    ) {
        let cpu = cpuSeconds(end) - cpuSeconds(start)
        let wakeups = end.ri_pkg_idle_wkups - start.ri_pkg_idle_wkups
            + end.ri_interrupt_wkups - start.ri_interrupt_wkups
        print("""
            {"cpu_ms_per_s": \(cpu * 1000 / elapsed), \
            "wakeups_per_s": \(Double(wakeups) / elapsed), \
            "footprint_mb": \(Double(end.ri_phys_footprint) / 1_048_576), \
            "window_visible": \(visible)}
            """)
    }

    /// The app's own panel, nearly transparent rather than hidden: SwiftUI may stop timelines in
    /// an occluded window, which would measure nothing.
    private static func show(_ scene: ShotScene) -> NotchPanel {
        let panel = NotchPanel()
        panel.alphaValue = 0.02
        let host = FirstMouseHostingView(rootView: scene.notchView())
        host.sizingOptions = []
        panel.contentView = host
        if let geometry = NotchGeometry.current() {
            panel.setFrame(geometry.panelFrame(), display: true)
        }
        panel.orderFrontRegardless()
        return panel
    }

    private static func usage() -> rusage_info_v4 {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard status == 0 else {
            fail("proc_pid_rusage failed: \(String(cString: strerror(errno)))")
        }
        return info
    }

    /// `ri_user_time` and `ri_system_time` count mach ticks, not nanoseconds.
    private static func cpuSeconds(_ info: rusage_info_v4) -> Double {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        let ticks = Double(info.ri_user_time + info.ri_system_time)
        return ticks * Double(base.numer) / Double(base.denom) / 1e9
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("perf-probe: \(message)\n".utf8))
        exit(1)
    }
}
#endif
