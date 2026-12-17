import Observation
import ServiceManagement

/// Open at login through `SMAppService.mainApp`. The status is re-read rather than stored,
/// because the user can switch it off in System Settings without opening ShibaNotch.
@MainActor
@Observable
final class LoginItem {
    private(set) var status: SMAppService.Status = SMAppService.mainApp.status
    private(set) var lastError: String?

    var isOn: Bool { status == .enabled || status == .requiresApproval }

    var statusText: String {
        switch status {
        case .enabled: "On"
        case .requiresApproval: "Waiting for approval in System Settings › Login Items"
        case .notRegistered: "Off"
        case .notFound: "macOS cannot find this app as a login item"
        @unknown default: "Unknown status"
        }
    }

    func refresh() {
        status = SMAppService.mainApp.status
    }

    func setOn(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
