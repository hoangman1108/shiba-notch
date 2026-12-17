/// The text-editing shortcuts a main menu's Edit items would answer. The app has no main
/// menu, so the notch panel maps these itself.
public enum EditShortcut: Equatable, Sendable {
    case cut, copy, paste, selectAll, undo, redo

    /// The shortcut for a key typed with these modifiers, or nil when it is not one.
    /// `key` is the character without modifiers; its case doesn't matter.
    public static func matching(
        key: String, command: Bool, shift: Bool, option: Bool, control: Bool
    ) -> EditShortcut? {
        guard command, !option, !control else { return nil }
        switch (key.lowercased(), shift) {
        case ("x", false): return .cut
        case ("c", false): return .copy
        case ("v", false): return .paste
        case ("a", false): return .selectAll
        case ("z", false): return .undo
        case ("z", true): return .redo
        default: return nil
        }
    }
}
