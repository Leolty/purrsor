import AppKit
import CatKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private var stage: Stage?
    private var menu: StatusMenu?
    private var home: HomeWindow?
    private var shortcut: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A second copy would hide the pointer a second time. Bring the first one forward instead.
        let others = Bundle.main.bundleIdentifier.map(NSRunningApplication.runningApplications(withBundleIdentifier:)) ?? []
        if let other = others.first(where: { $0 != .current }) {
            other.activate()
            NSApp.terminate(nil)
            return
        }
        do {
            let stage = try Stage(preferences: preferences)
            self.stage = stage
            menu = StatusMenu(stage: stage, preferences: preferences) { [weak self] in self?.openHome() }
            shortcut = HotKey { stage.set(.byHand, !stage.isPausedByHand) }
            #if DEBUG
            Rehearsal.extras = ["home": openHome, "about": About.show, "menu": { [weak self] in self?.menu?.showBriefly() }, "pause": { stage.set(.byHand, !stage.isPausedByHand) }, "grab": { stage.rehearse(holding: true) }, "drop": { stage.rehearse(holding: false) }]
            #endif
        } catch {
            let alert = NSAlert()
            alert.messageText = "Purrsor can’t draw the cat on this Mac"
            alert.informativeText = "It needs a graphics processor that supports Metal. Your normal pointer has not been changed.\n\n\(error.localizedDescription)"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        if !preferences.welcomed {
            preferences.welcomed = true
            openHome()
        }
    }

    /// Opening the app again while it is running shows the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openHome()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { stage?.stop() }

    private func openHome() {
        guard let stage else { return }
        if home == nil { home = HomeWindow(stage: stage, preferences: preferences) }
        home?.open()
    }
}
