import Foundation

public enum SocketRelease {
    /// Polls until nothing listens on `path`, or `timeout` passes. Returns whether it came free.
    /// A probe that errors counts as free, so `HookServer.start()` reports the real error.
    public static func waitUntilFree(
        path: String,
        timeout: Duration,
        poll: Duration = .milliseconds(100)
    ) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while (try? UnixSocketFile.isLive(path: path)) == true {
            guard clock.now < deadline else { return false }
            try? await Task.sleep(for: poll)
        }
        return true
    }
}
