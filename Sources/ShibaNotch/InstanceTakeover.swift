import AppKit
import NotchCore

/// Only one copy can own the hook socket. The newest launch wins: it asks older copies to quit,
/// which lets them answer waiting approvals with `{}` and remove the socket, then takes over.
@MainActor
enum InstanceTakeover {
    private static let gracefulWait: Duration = .seconds(5)
    private static let forcedWait: Duration = .seconds(2)

    static func quitOtherCopies() async {
        let others = otherCopies()
        guard !others.isEmpty else { return }
        let path = NotchPaths.socketURL.path
        others.forEach { $0.terminate() }
        if await SocketRelease.waitUntilFree(path: path, timeout: gracefulWait) { return }
        // A copy stuck in a modal alert never answers the quit event.
        others.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
        _ = await SocketRelease.waitUntilFree(path: path, timeout: forcedWait)
    }

    /// Matches installed and dev-bundle copies by bundle id, and `swift run` binaries by name.
    /// Only older copies count, so two copies launched together do not quit each other.
    private static func otherCopies() -> [NSRunningApplication] {
        let me = NSRunningApplication.current
        return NSWorkspace.shared.runningApplications.filter { app in
            guard app.processIdentifier != me.processIdentifier, isOlder(app, than: me) else {
                return false
            }
            if let id = app.bundleIdentifier, id == me.bundleIdentifier { return true }
            return app.executableURL?.lastPathComponent == "ShibaNotch"
        }
    }

    private static func isOlder(
        _ app: NSRunningApplication, than me: NSRunningApplication
    ) -> Bool {
        guard let theirs = app.launchDate, let mine = me.launchDate, theirs != mine else {
            return app.processIdentifier < me.processIdentifier
        }
        return theirs < mine
    }
}
