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

    static func make(open: @escaping (HomeWindow.Page) -> Void) -> NSMenu {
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
            Item("About Purrsor") { About.show() }, Item("Check for Updates…") { Task { await Updates.check() } }, .separator(),
            Item("Settings…", key: ",") { open(.settings) }, .separator(),
            standard("Hide Purrsor", #selector(NSApplication.hide(_:)), "h"), standard("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), standard("Show All", #selector(NSApplication.unhideAllApplications(_:))), .separator(),
            standard("Quit Purrsor", #selector(NSApplication.terminate(_:)), "q"),
        ])
        _ = menu("Edit", [
            standard("Undo", Selector(("undo:")), "z"), standard("Redo", Selector(("redo:")), "z", [.command, .shift]), .separator(),
            standard("Cut", #selector(NSText.cut(_:)), "x"), standard("Copy", #selector(NSText.copy(_:)), "c"), standard("Paste", #selector(NSText.paste(_:)), "v"), standard("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        _ = menu("View", zip(HomeWindow.Page.allCases, 1...).map { page, i in Item(page.rawValue, key: "\(i)") { open(page) } })
        NSApp.windowsMenu = menu("Window", [
            standard("Close", #selector(NSWindow.performClose(_:)), "w"), standard("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
        ])
        NSApp.helpMenu = menu("Help", [Item("Purrsor on GitHub") { NSWorkspace.shared.open(About.repository) }])
        return bar
    }
}
