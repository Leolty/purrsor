import AppKit

/// The menus at the top of the screen while the window is open.
@MainActor enum MainMenu {
    /// Runs a closure when it is chosen.
    final class Item: NSMenuItem {
        private var run: (() -> Void)?
        convenience init(_ title: String, key: String = "", on: Bool = false, _ run: @escaping () -> Void) {
            self.init(title: title, action: #selector(fire), keyEquivalent: key)
            self.run = run
            target = self
            state = on ? .on : .off
        }
        @objc private func fire() { run?() }
    }

    static func make(strings tr: L10n, open: @escaping (HomeWindow.Page) -> Void) -> NSMenu {
        func standard(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            return item
        }
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let parent = NSMenuItem(), menu = NSMenu(title: title)
            menu.items = items
            parent.submenu = menu
            bar.addItem(parent)
            return menu
        }
        _ = menu("Purrsor", [
            Item(tr("About Purrsor")) { About.show(tr) }, Item(tr("Check for Updates…")) { Task { await Updates.check(tr) } }, .separator(),
            Item(tr("Settings…"), key: ",") { open(.settings) }, .separator(),
            standard(tr("Hide Purrsor"), #selector(NSApplication.hide(_:)), "h"),
            standard(tr("Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            standard(tr("Show All"), #selector(NSApplication.unhideAllApplications(_:))), .separator(),
            standard(tr("Quit Purrsor"), #selector(NSApplication.terminate(_:)), "q"),
        ])
        _ = menu(tr("Edit"), [
            standard(tr("Undo"), Selector(("undo:")), "z"), standard(tr("Redo"), Selector(("redo:")), "z", [.command, .shift]), .separator(),
            standard(tr("Cut"), #selector(NSText.cut(_:)), "x"), standard(tr("Copy"), #selector(NSText.copy(_:)), "c"),
            standard(tr("Paste"), #selector(NSText.paste(_:)), "v"), standard(tr("Select All"), #selector(NSText.selectAll(_:)), "a"),
        ])
        _ = menu(tr("View"), zip(HomeWindow.Page.allCases, 1...).map { page, i in Item(tr(page.rawValue), key: "\(i)") { open(page) } })
        NSApp.windowsMenu = menu(tr("Window"), [
            standard(tr("Close"), #selector(NSWindow.performClose(_:)), "w"), standard(tr("Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"),
        ])
        NSApp.helpMenu = menu(tr("Help"), [Item(tr("Purrsor on GitHub")) { NSWorkspace.shared.open(About.repository) }])
        return bar
    }
}
