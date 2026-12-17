import Foundation
import NotchCore

extension AppModel {
    private static let usageInterval: Duration = .seconds(5 * 60)

    /// Reads only what the transcripts gained since the last call. A call while one is still
    /// running is dropped: the running one already sees the newest bytes it can.
    func refreshUsage() {
        guard usageRefresh == nil else { return }
        let store = usageStore
        usageRefresh = Task { [weak self] in
            let report = await store.refresh(now: Date())
            guard let self else { return }
            usage = report
            usageRefresh = nil
        }
    }

    func startUsagePolling() {
        usageTimer = Task { [weak self] in
            while !Task.isCancelled {
                self?.refreshUsage()
                do {
                    try await Task.sleep(for: Self.usageInterval)
                } catch {
                    return
                }
            }
        }
    }
}
