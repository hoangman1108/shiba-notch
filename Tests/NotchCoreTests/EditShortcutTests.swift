import Testing

@testable import NotchCore

@Suite struct EditShortcutTests {
    private func match(
        _ key: String, shift: Bool = false, option: Bool = false, control: Bool = false,
        command: Bool = true
    ) -> EditShortcut? {
        EditShortcut.matching(
            key: key, command: command, shift: shift, option: option, control: control)
    }

    @Test func commandLettersMapToTheEditActions() {
        #expect(match("x") == .cut)
        #expect(match("c") == .copy)
        #expect(match("v") == .paste)
        #expect(match("a") == .selectAll)
        #expect(match("z") == .undo)
        #expect(match("Z", shift: true) == .redo)
    }

    @Test func otherModifiersOrKeysAreNotEditShortcuts() {
        #expect(match("v", command: false) == nil)
        #expect(match("v", shift: true) == nil)
        #expect(match("v", option: true) == nil)
        #expect(match("v", control: true) == nil)
        #expect(match("g", shift: true) == nil)
        #expect(match("") == nil)
    }
}
