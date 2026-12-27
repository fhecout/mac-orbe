import AppKit

/// The menu bar stays hidden because Mac Orbe is an accessory app.
/// The Edit menu still has to exist: without it, ⌘V, ⌘C, ⌘X and ⌘A do nothing in text fields.
enum AppMenu {
    static func install() {
        let main = NSMenu()
        let edit = NSMenuItem()
        edit.submenu = editMenu()
        main.addItem(edit)
        NSApp.mainMenu = main
    }

    static func editMenu() -> NSMenu {
        let menu = NSMenu(title: "Editar")
        menu.addItem(item("Desfazer", action: "undo:", key: "z"))
        let redo = item("Refazer", action: "redo:", key: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(redo)
        menu.addItem(.separator())
        menu.addItem(item("Recortar", action: "cut:", key: "x"))
        menu.addItem(item("Copiar", action: "copy:", key: "c"))
        menu.addItem(item("Colar", action: "paste:", key: "v"))
        menu.addItem(item("Selecionar Tudo", action: "selectAll:", key: "a"))
        return menu
    }

    private static func item(_ title: String, action: String, key: String) -> NSMenuItem {
        // A nil target sends the action to the focused text field.
        NSMenuItem(title: title, action: Selector(action), keyEquivalent: key)
    }
}
