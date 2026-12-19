import AppKit

/// Runs the system share picker and AirDrop. Both report back through delegates, and nothing
/// else holds on to them while their window is up.
@MainActor
final class ShelfSharing: NSObject, @MainActor NSSharingServicePickerDelegate,
    NSSharingServiceDelegate {
    static let shared = ShelfSharing()

    private var picker: NSSharingServicePicker?
    private var service: NSSharingService?
    private var onClosed: ((_ choseService: Bool) -> Void)?
    private var onFinished: (((any Error)?) -> Void)?

    func canAirDrop(_ files: [URL]) -> Bool {
        NSSharingService(named: .sendViaAirDrop)?.canPerform(withItems: files) == true
    }

    func airDrop(_ files: [URL], onFinished: @escaping ((any Error)?) -> Void) {
        guard let service = NSSharingService(named: .sendViaAirDrop) else { return }
        self.onFinished = onFinished
        self.service = service
        service.delegate = self
        service.perform(withItems: files)
    }

    func showPicker(
        for files: [URL], from anchor: NSView,
        onClosed: @escaping (_ choseService: Bool) -> Void,
        onFinished: @escaping ((any Error)?) -> Void
    ) {
        self.onClosed = onClosed
        self.onFinished = onFinished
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

    private func finish(_ error: (any Error)?) {
        service = nil
        onFinished?(error)
        onFinished = nil
    }
}
