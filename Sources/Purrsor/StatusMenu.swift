import AppKit
import CatKit
import ServiceManagement

/// The paw in the menu bar.
@MainActor final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let stage: Stage, preferences: Preferences
    private let open: (HomeWindow.Page?) -> Void
    private var watch: Any?

    init(stage: Stage, preferences: Preferences, open: @escaping (HomeWindow.Page?) -> Void) {
        self.stage = stage
        self.preferences = preferences
        self.open = open
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        watch = stage.$pauses.sink { [weak self] pauses in
            let symbol = pauses.contains(.byHand) || pauses.contains(.app) ? "pawprint" : "pawprint.fill"
            self?.item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Purrsor")
        }
    }

    #if DEBUG
    /// Opens the menu for a moment, for pictures.
    func showBriefly() {
        let timer = Timer(timeInterval: 1, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.item.menu?.cancelTracking() } }
        RunLoop.main.add(timer, forMode: .common)
        DispatchQueue.main.async { self.item.button?.performClick(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            func list(_ menu: NSMenu, _ indent: String) { for i in menu.items { print(indent + (i.isSeparatorItem ? "--" : (i.state == .on ? "✓ " : "  ") + i.title)); i.submenu.map { list($0, indent + "      ") } } }
            self.item.menu.map { list($0, "") }
            fflush(stdout)
        }
    }
    #endif

    // MARK: Building the menu

    private typealias Item = MainMenu.Item

    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.submenu = NSMenu()
        parent.submenu?.items = items
        return parent
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let p = preferences, stage = stage, open = open
        menu.removeAllItems()

        let pause = Item(stage.isPausedByHand ? "Bring the Cat Back" : "Use the Normal Pointer") { stage.set(.byHand, !stage.isPausedByHand) }
        pause.keyEquivalent = "p"
        pause.keyEquivalentModifierMask = [.control, .option, .command]
        menu.addItem(pause)
        if let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier, id != Bundle.main.bundleIdentifier {
            let isOn = p.pausedApps.contains(id)
            menu.addItem(Item("Always Use It in \(front.localizedName ?? id)", on: isOn) { if isOn { p.pausedApps.remove(id) } else { p.pausedApps.insert(id) } })
        }
        menu.addItem(.separator())
        menu.addItem(submenu("Character", Pet.all.map { pet in Item(pet.name, on: p.pet.id == pet.id) { p.choose(pet) } } + [.separator(), Item("Change Its Look…") { open(.look) }]))
        menu.addItem(submenu("Size", [0.5, 0.75, 1, 1.5, 2].map { size in Item("\(Int(size * 100))%", on: abs(p.size - size) < 0.01) { p.size = size } }))
        menu.addItem(submenu("Dot", [
            Item("Always", on: p.dot == .always) { p.dot = .always }, Item("Only When the Cat Is Away", on: p.dot == .automatic) { p.dot = .automatic }, Item("Never", on: p.dot == .never) { p.dot = .never },
            .separator(), Item("Change Its Color…") { open(.look) },
        ]))
        menu.addItem(Item("Sounds", on: p.sounds) { p.sounds.toggle() })
        menu.addItem(Item("Naps", on: p.naps) { p.naps.toggle() })
        menu.addItem(Item("Hide While Typing", on: p.hidesWhileTyping) { p.hidesWhileTyping.toggle() })
        menu.addItem(Item("Ball of Yarn", on: p.yarn) { p.yarn.toggle() })
        menu.addItem(.separator())
        menu.addItem(Item("Open Purrsor…") { open(nil) })
        menu.addItem(Item("Settings…", key: ",") { open(.settings) })
        menu.addItem(Item("Open at Login", on: LoginItem.isOn) { LoginItem.isOn.toggle() })
        menu.addItem(Item("Check for Updates…") { Task { await Updates.check() } })
        menu.addItem(Item("About Purrsor") { About.show() })
        menu.addItem(.separator())
        menu.addItem(Item("Quit Purrsor") { NSApp.terminate(nil) })
    }
}

@MainActor enum LoginItem {
    static var isOn: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                let alert = NSAlert()
                alert.messageText = "macOS didn’t accept the change"
                alert.informativeText = "Move Purrsor to your Applications folder and try again, or change it in System Settings under General, Login Items.\n\n\(error.localizedDescription)"
                NSApp.comeForward()
                alert.runModal()
            }
        }
    }
}

@MainActor enum About {
    static let repository = URL(string: "https://github.com/Leolty/purrsor")!
    static let post = URL(string: "https://x.com/bitan_builds/status/2136065279038029899")!

    static func show() {
        let text = NSMutableAttributedString()
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.paragraphSpacing = 6
        func add(_ s: String, _ link: URL? = nil) {
            var attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: style]
            attributes[.link] = link
            text.append(NSAttributedString(string: s, attributes: attributes))
        }
        add("Inspired by, and a replica of, the cat cursor in ")
        add("bitan paul’s post on X", post)
        add(".\nBuilt by Claude Code (Opus 5.6 Max).\n")
        add("Source code", repository)
        NSApp.comeForward()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: text])
    }
}

extension NSApplication {
    /// Brings Purrsor to the front, because someone has just asked for one of its windows.
    ///
    /// `activate()` alone is ignored when a menu bar app has only just been opened, and the window would stay behind the others.
    func comeForward() { activate(ignoringOtherApps: true) }
}

/// Asks GitHub for the newest release, only when told to.
@MainActor enum Updates {
    private struct Release: Decodable { let tag_name: String, html_url: URL }

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "test"

    static func check() async {
        let alert = NSAlert(), current = version
        do {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/Leolty/purrsor/releases/latest")!, timeoutInterval: 15)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, _) = try await URLSession.shared.data(for: request)
            let release = try JSONDecoder().decode(Release.self, from: data), newest = release.tag_name.trimmingCharacters(in: ["v"])
            if newest.compare(current, options: .numeric) == .orderedDescending {
                alert.messageText = "Purrsor \(newest) is available"
                alert.informativeText = "You have version \(current)."
                alert.addButton(withTitle: "Open the Download Page")
                alert.addButton(withTitle: "Later")
                NSApp.comeForward()
                if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.html_url) }
                return
            }
            alert.messageText = "Purrsor is up to date"
            alert.informativeText = "Version \(current) is the newest one."
        } catch {
            alert.messageText = "Couldn’t check for updates"
            alert.informativeText = error.localizedDescription
        }
        NSApp.comeForward()
        alert.runModal()
    }
}
