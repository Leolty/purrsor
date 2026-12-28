import AppKit
import CatKit
import Combine

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private var stage: Stage?
    private var menu: StatusMenu?
    private var home: HomeWindow?
    private var shortcut: HotKey?
    private var languageChanges: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let folder = ProcessInfo.processInfo.environment["CAT_PAGES"] { photograph(to: folder); return }
        #endif
        // A second copy would hide the pointer a second time. Open the window of the first one instead.
        let others = Bundle.main.bundleIdentifier.map(NSRunningApplication.runningApplications(withBundleIdentifier:)) ?? []
        if let other = others.first(where: { $0 != .current }) {
            guard let url = other.bundleURL else { NSApp.terminate(nil); return }
            NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in DispatchQueue.main.async { NSApp.terminate(nil) } }
            return
        }
        do {
            let stage = try Stage(preferences: preferences)
            self.stage = stage
            #if DEBUG
            if Rehearsal.isOffstage { NSApp.setActivationPolicy(.accessory) }
            #endif
            menu = StatusMenu(stage: stage, preferences: preferences) { [weak self] in self?.openHome($0) }
            languageChanges = preferences.$strings.removeDuplicates().sink { [weak self] strings in
                NSApp.mainMenu = MainMenu.make(strings: strings) { [weak self] in self?.openHome($0) }
            }
            shortcut = HotKey { stage.set(.byHand, !stage.isPausedByHand) }
            #if DEBUG
            Rehearsal.extras = ["home": { [weak self] in self?.openHome(.playground) }, "look": { [weak self] in self?.openHome(.look) }, "settings": { [weak self] in self?.openHome(.settings) }, "close": { NSApp.keyWindow?.performClose(nil) }, "about": { [weak self] in if let self { About.show(self.preferences.strings) } }, "menu": { [weak self] in self?.menu?.showBriefly() }, "pause": { stage.set(.byHand, !stage.isPausedByHand) }, "grab": { stage.rehearse(holding: true) }, "drop": { stage.rehearse(holding: false) }]
            Rehearsal.extras["table grab"] = { [weak self] in self?.home?.model.playground.table.rehearsePress(); stage.rehearse(holding: true) }
            Rehearsal.extras["table drop"] = { [weak self] in self?.home?.model.playground.table.rehearseRelease(); stage.rehearse(holding: false) }
            Rehearsal.extras["film"] = { [weak self] in self?.home?.model.playground.setFilm(true) }
            Rehearsal.extras["click through"] = { [weak self] in self?.home?.clickThrough() }
            Rehearsal.extras["shut"] = { [weak self] in self?.home?.shut() }
            Rehearsal.extras["corner"] = { [weak self] in self?.home?.moveToCorner() }
            #endif
        } catch {
            let alert = NSAlert()
            alert.messageText = preferences.strings("Purrsor can’t draw the cat on this Mac")
            alert.informativeText = preferences.strings("It needs a graphics processor that supports Metal. Your normal pointer has not been changed.") + "\n\n" + error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        // Whoever opens an app wants to see it. At login nobody has asked for a window.
        if !Self.wasOpenedAtLogin { openHome() }
    }

    /// macOS says so in the message that opens the app.
    private static var wasOpenedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == AEEventID(kAEOpenApplication) && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    /// Opening the app again while it is running shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openHome()
        return false
    }

    #if DEBUG
    /// With CAT_PAGES set to a folder, saves pictures of the window's pages there and quits. It leaves the pointer and everyone's settings alone.
    private func photograph(to folder: String) {
        let suite = "io.github.leolty.purrsor.pages", store = UserDefaults(suiteName: suite)!
        store.removePersistentDomain(forName: suite)
        let preferences = Preferences(store: store)
        guard let stage = try? Stage(preferences: preferences, isPaused: true) else { exit(1) }
        self.stage = stage
        home = HomeWindow(stage: stage, preferences: preferences)
        home?.photograph(to: folder) { page in
            if ProcessInfo.processInfo.environment["CAT_CHANGED"] == nil { return }
            if page == .look { preferences.choose(.orange); preferences.taste.pattern = .socks; preferences.taste[.ears] = 1.3; preferences.taste[.eyes] = 1.24 }
            if page == .settings { preferences.pausedApps = ["com.apple.Safari", "com.apple.Preview"] }
        }
    }
    #endif

    func applicationDidBecomeActive(_ notification: Notification) { preferences.refreshSystemLanguage() }

    func applicationWillTerminate(_ notification: Notification) { stage?.stop() }

    private func openHome(_ page: HomeWindow.Page? = nil) {
        guard let stage else { return }
        if home == nil { home = HomeWindow(stage: stage, preferences: preferences) }
        home?.open(page)
    }
}
