import AppKit
import CatKit
import SwiftUI

/// The app's window: a place to try what the cat can do, what it looks like, and how it behaves.
///
/// While it is open, Purrsor is an app like any other, with an icon in the Dock and a menu bar. Without it, only the paw at the top of the screen is left.
@MainActor final class HomeWindow: NSObject, NSWindowDelegate {
    enum Page: String, CaseIterable { case playground = "Playground", look = "Look", settings = "Settings" }

    /// Which page is shown, and what the pages need.
    @MainActor final class Model: ObservableObject {
        let stage: Stage, preferences: Preferences, tiles: Tiles, mirror: Mirror, portraits: Portraits, playground: Playground, system = SystemState()
        var isOpen = false { didSet { run() } }
        @Published var page = Page.playground { didSet { run(); if page != .look { NSColorPanel.shared.orderOut(nil) } } }

        init(stage: Stage, preferences: Preferences) {
            self.stage = stage
            self.preferences = preferences
            tiles = Tiles(stage: stage, preferences: preferences)
            mirror = Mirror(renderer: stage.renderer, preferences: preferences)
            portraits = Portraits(renderer: stage.renderer)
            playground = Playground(stage: stage)
        }

        /// Only what can be seen is kept moving.
        private func run() {
            isOpen && page == .playground ? tiles.start() : tiles.stop()
            isOpen && page == .playground ? playground.start() : playground.stop()
            isOpen && page == .look ? mirror.start() : mirror.stop()
        }
    }

    private let window: NSWindow
    let model: Model

    init(stage: Stage, preferences: Preferences) {
        model = Model(stage: stage, preferences: preferences)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: Style.window), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.title = "Purrsor"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(Style.wall)
        let content = NSHostingView(rootView: HomeView(model: model, stage: stage))
        content.safeAreaRegions = []  // the title bar is see-through and shares the space
        window.contentView = content
        window.delegate = self
        window.center()
    }

    func open(_ page: Page?) {
        if let page { model.page = page }
        model.system.check()
        model.isOpen = true
        #if DEBUG
        if Rehearsal.isOffstage { return pose() }
        #endif
        NSApp.setActivationPolicy(.regular)
        NSApp.comeForward()
        window.makeKeyAndOrderFront(nil)
        #if DEBUG
        for wait in [0.1, 0.6, 2] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { Rehearsal.note("window opened \(wait) s ago, active \(NSApp.isActive), key \(self.window.isKeyWindow)") } }
        #endif
    }

    #if DEBUG
    /// Where a script expects it: 100 points from the left and the top of the main display.
    func moveToCorner() { if !Rehearsal.isOffstage { window.setFrameTopLeftPoint(NSPoint(x: 100, y: CGDisplayBounds(CGMainDisplayID()).height - 100)) } }

    /// Looks like the window in front, although it isn't.
    private final class PosingWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
        @objc func hasKeyAppearance() -> Bool { true }
        @objc func hasMainAppearance() -> Bool { true }
        @objc func _hasActiveControls() -> Bool { true }
    }

    private func pose() {
        object_setClass(window, PosingWindow.self)
        window.setFrameOrigin(NSPoint(x: -9000, y: -9000))
        window.orderBack(nil)
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification] { NotificationCenter.default.post(name: name, object: window) }
    }

    /// Saves a picture of every page, from a window that nobody gets to see.
    func photograph(to folder: String, _ change: @escaping (Page) -> Void) {
        pose()
        model.isOpen = true
        func next(_ pages: ArraySlice<Page>) {
            guard let page = pages.first else { exit(0) }
            model.page = page
            change(page)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                Rehearsal.save(self.window, as: "\(folder)/page-\(page.rawValue.lowercased()).png")
                next(pages.dropFirst())
            }
        }
        next(Page.allCases[...])
    }
    #endif

    func windowWillClose(_ notification: Notification) {
        model.isOpen = false
        NSColorPanel.shared.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
        NSApp.hide(nil)  // gives the keyboard back to the app that had it before. The cat stays, because its windows cannot be hidden
    }
}

private struct HomeView: View {
    @ObservedObject var model: HomeWindow.Model
    @ObservedObject var stage: Stage

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Choice(options: HomeWindow.Page.allCases.map { ($0, $0.rawValue) }, chosen: model.page) { model.page = $0 }
                HStack {
                    Spacer()
                    Pill(stage.isPausedByHand ? "Bring the cat back" : "Use the normal pointer") { stage.set(.byHand, !stage.isPausedByHand) }
                        .help("⌃⌥⌘P does the same from anywhere")
                }
            }
            .padding(.horizontal, 32).padding(.top, 18)

            switch model.page {
            case .playground: PlaygroundPage(stage: stage, preferences: model.preferences, tiles: model.tiles, playground: model.playground)
            case .look: LookPage(preferences: model.preferences, mirror: model.mirror, portraits: model.portraits)
            case .settings: SettingsPage(preferences: model.preferences, system: model.system)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Style.ink)
        .frame(width: Style.window.width, height: Style.window.height)
    }
}
