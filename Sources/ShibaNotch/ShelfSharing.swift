import AppKit

/// One trip through the system share picker or AirDrop. Both report back through delegates they
/// do not retain, so each share keeps itself until it ends.
@MainActor
final class ShelfSharing: NSObject, @MainActor NSSharingServicePickerDelegate,
    NSSharingServiceDelegate {
    private static var active: Set<ShelfSharing> = []

    /// For a service that never reports back. Long, as a service may still be reading the files.
    private static let holdLimit: Duration = .seconds(24 * 60 * 60)

    static var filesInUse: [URL] { active.flatMap(\.files) }

    private let files: [URL]
    private let onFinished: ((any Error)?) -> Void
    private let onExpired: () -> Void
    private var onClosed: ((_ choseService: Bool) -> Void)?
    private var picker: NSSharingServicePicker?
    private var service: NSSharingService?
    private var expiry: Task<Void, Never>?

    /// `onExpired` runs instead of `onFinished` when the service never reports back.
    init(
        _ files: [URL], onFinished: @escaping ((any Error)?) -> Void,
        onExpired: @escaping () -> Void
    ) {
        self.files = files
        self.onFinished = onFinished
        self.onExpired = onExpired
    }

    static func canAirDrop(_ files: [URL]) -> Bool {
        NSSharingService(named: .sendViaAirDrop)?.canPerform(withItems: files) == true
    }

    func airDrop() {
        guard let service = NSSharingService(named: .sendViaAirDrop) else { return }
        Self.active.insert(self)
        self.service = service
        service.delegate = self
        startExpiry()
        service.perform(withItems: files)
    }

    func showPicker(from anchor: NSView, onClosed: @escaping (_ choseService: Bool) -> Void) {
        Self.active.insert(self)
        self.onClosed = onClosed
        let picker = NSSharingServicePicker(items: files)
        self.picker = picker
        picker.delegate = self
        picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    func sharingServicePicker(
        _ picker: NSSharingServicePicker, delegateFor service: NSSharingService
    ) -> (any NSSharingServiceDelegate)? {
        self
    }

    /// No service means the picker was closed without choosing one.
    func sharingServicePicker(
        _ picker: NSSharingServicePicker, didChoose service: NSSharingService?
    ) {
        self.service = service
        self.picker = nil
        if service == nil {
            Self.active.remove(self)
        } else {
            startExpiry()
        }
        onClosed?(service != nil)
        onClosed = nil
    }

    func sharingService(_ service: NSSharingService, didShareItems items: [Any]) {
        finish(nil)
    }

    func sharingService(
        _ service: NSSharingService, didFailToShareItems items: [Any], error: any Error
    ) {
        finish(error)
    }

    private func startExpiry() {
        expiry = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.holdLimit)
            } catch {
                return
            }
            guard let self, Self.active.remove(self) != nil else { return }
            onExpired()
        }
    }

    private func finish(_ error: (any Error)?) {
        guard Self.active.remove(self) != nil else { return }
        expiry?.cancel()
        onFinished(error)
    }
}
