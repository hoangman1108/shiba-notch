import Carbon.HIToolbox
import Foundation

struct HotKeyError: Error, CustomStringConvertible {
    let operation: String
    let status: OSStatus

    var description: String { "\(operation) failed with OSStatus \(status)" }
}

/// Global Ctrl+Option+Space. Carbon's C callback cannot capture context, so the action lives
/// in a main-actor static that the callback reaches after hopping to the main actor.
@MainActor
final class HotKey {
    /// Must match the key code and modifiers passed to RegisterEventHotKey below.
    static let symbols = "⌃⌥Space"
    static let spokenName = "Control-Option-Space"

    private static var action: (@MainActor () -> Void)?
    private static let signature: OSType = 0x5348_4E54

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    init(action: @escaping @MainActor () -> Void) throws {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ in
                Task { @MainActor in HotKey.action?() }
                return noErr
            },
            1,
            &eventType,
            nil,
            &handlerRef
        )
        guard installStatus == noErr else {
            throw HotKeyError(operation: "InstallEventHandler", status: installStatus)
        }
        let registerStatus = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(controlKey | optionKey),
            EventHotKeyID(signature: Self.signature, id: 1),
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        guard registerStatus == noErr else {
            if let handlerRef { RemoveEventHandler(handlerRef) }
            handlerRef = nil
            throw HotKeyError(operation: "RegisterEventHotKey", status: registerStatus)
        }
        Self.action = action
    }

    isolated deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
        Self.action = nil
    }
}
