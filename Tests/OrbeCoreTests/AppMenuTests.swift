import AppKit
import Testing
@testable import OrbeCore

@Suite struct AppMenuTests {
    @Test func editMenuKeepsTheStandardEditingShortcuts() {
        let items = AppMenu.editMenu().items.filter { !$0.isSeparatorItem }
        func shortcut(_ action: String) -> NSMenuItem? { items.first { $0.action == Selector(action) } }
        #expect(shortcut("paste:")?.keyEquivalent == "v")
        #expect(shortcut("copy:")?.keyEquivalent == "c")
        #expect(shortcut("cut:")?.keyEquivalent == "x")
        #expect(shortcut("selectAll:")?.keyEquivalent == "a")
        #expect(shortcut("undo:")?.keyEquivalent == "z")
        #expect(shortcut("redo:")?.keyEquivalent == "z")
        #expect(shortcut("redo:")?.keyEquivalentModifierMask == [.command, .shift])
        #expect(items.allSatisfy { $0.target == nil })
    }
}
