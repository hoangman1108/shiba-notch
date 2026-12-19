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

    /// The Simulator tab on the real booted simulator, instead of a staged frame.
    static let liveSimulatorScene = "panel-simulator-live"

    static func run(scene name: String, seconds: TimeInterval) {
        let simulator = name == liveSimulatorScene ? SimulatorModel() : nil
        guard let scene = simulator == nil ? ShotScene(rawValue: name) : .simulator else {
            let known = (ShotScene.allCases.map(\.rawValue) + [liveSimulatorScene])
                .joined(separator: ", ")
            fail("unknown scene \(name); expected one of \(known)")
        }
        Task {
            let panel = show(scene.notchView(simulator: simulator))
            await pause(settleSeconds)
            let start = usage()
            let shownBefore = simulator?.mirror.shownFrames ?? 0
            let began = Date()
            await pause(seconds)
            let elapsed = Date().timeIntervalSince(began)
            report(
                from: start, to: usage(), elapsed: elapsed,
                visible: panel.occlusionState.contains(.visible))
            if let simulator {
                reportMirror(
                    simulator, shown: simulator.mirror.shownFrames - shownBefore,
                    elapsed: elapsed)
            }
            exit(0)
        }
        NSApplication.shared.run()
    }

    static func pause(_ seconds: TimeInterval) async {
        do {
            try await Task.sleep(for: .seconds(seconds))
        } catch {
            fail("interrupted: \(error)")
        }
    }

    /// A second JSON line: whether the mirror ran live on an on-screen Simulator window, and
    /// how many new pictures it showed.
    private static func reportMirror(
        _ simulator: SimulatorModel, shown: Int, elapsed: TimeInterval
    ) {
        let live = simulator.mirror.mode == .live
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
            as? [[String: Any]] ?? []
        let onScreen = windows.contains {
            $0[kCGWindowOwnerName as String] as? String == "Simulator"
                && $0[kCGWindowName as String] as? String == simulator.device?.name
        }
        print("""
            {"mirror_live": \(live), "sim_window_onscreen": \(onScreen), \
            "shown_frames_per_s": \(Double(shown) / elapsed)}
            """)
    }

    private static func report(
        from start: rusage_info_v4, to end: rusage_info_v4, elapsed: TimeInterval, visible: Bool
    ) {
        let cpu = cpuSeconds(end) - cpuSeconds(start)
        let wakeups = end.ri_pkg_idle_wkups - start.ri_pkg_idle_wkups
            + end.ri_interrupt_wkups - start.ri_interrupt_wkups
        // CPU time depends on which core ran the work and at what clock; instructions do not.
        let instructions = Double(end.ri_instructions - start.ri_instructions)
        let cycles = Double(end.ri_cycles - start.ri_cycles)
        print("""
            {"cpu_ms_per_s": \(cpu * 1000 / elapsed), \
            "minstructions_per_s": \(instructions / 1e6 / elapsed), \
            "ghz": \(cpu > 0 ? cycles / cpu / 1e9 : 0), \
            "wakeups_per_s": \(Double(wakeups) / elapsed), \
            "footprint_mb": \(Double(end.ri_phys_footprint) / 1_048_576), \
            "window_visible": \(visible)}
            """)
    }

    /// The app's own panel, nearly transparent rather than hidden: SwiftUI may stop timelines in
    /// an occluded window, which would measure nothing.
    static func show(
        _ view: some View, onGeometry: (NotchGeometry) -> Void = { _ in }
    ) -> NotchPanel {
        let panel = NotchPanel()
        panel.alphaValue = 0.02
        // Without pointer events, or whoever uses the Mac meanwhile is measured too.
        panel.acceptsMouseMovedEvents = false
        let host = PointerlessHostingView(rootView: view)
        host.sizingOptions = []
        panel.contentView = host
        if let geometry = NotchGeometry.current() {
            onGeometry(geometry)
            panel.setFrame(geometry.panelFrame(), display: true)
        }
        panel.orderFrontRegardless()
        return panel
    }

    static func usage() -> rusage_info_v4 {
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
    static func cpuSeconds(_ info: rusage_info_v4) -> Double {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        let ticks = Double(info.ri_user_time + info.ri_system_time)
        return ticks * Double(base.numer) / Double(base.denom) / 1e9
    }

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("perf-probe: \(message)\n".utf8))
        exit(1)
    }
}

private final class PointerlessHostingView<Content: View>: NSHostingView<Content> {
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
#endif
