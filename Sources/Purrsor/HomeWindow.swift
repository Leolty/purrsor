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
        /// Whether any part of the window can be seen. It may be behind others.
        var isInView = true { didSet { if isInView != oldValue { run() } } }
        @Published var page = Page.playground { didSet { run(); if page != .look { HomeWindow.closeColors() } } }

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
            let isSeen = isOpen && isInView
            isSeen && page == .playground ? tiles.start() : tiles.stop()
            isSeen && page == .playground ? playground.start() : playground.stop()
            isSeen && page == .look ? mirror.start() : mirror.stop()
        }
    }

    private let window: NSWindow
    let model: Model

    /// Asking for the panel would make one, which takes 15 MB.
    private static func closeColors() { if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.orderOut(nil) } }

    init(stage: Stage, preferences: Preferences) {
        model = Model(stage: stage, preferences: preferences)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: Style.window), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.title = "Purrsor"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(Style.wall)
        let content = NSHostingView(rootView: HomeView(model: model, stage: stage, preferences: preferences))
        content.safeAreaRegions = []  // the title bar is see-through and shares the space
        content.sizingOptions = []  // the person decides how large it is
        window.contentView = content
        window.delegate = self
        window.contentMinSize = Style.smallestWindow
        let room = NSScreen.main?.visibleFrame.size ?? Style.window
        window.setContentSize(CGSize(width: min(Style.window.width, room.width - 40), height: min(Style.window.height, room.height - 40)))
        window.center()
        #if DEBUG
        if ProcessInfo.processInfo.environment["CAT_SMALL"] != nil { window.setContentSize(Style.smallestWindow) }
        if Rehearsal.isOffstage || ProcessInfo.processInfo.environment["CAT_PAGES"] != nil { return }
        #endif
        window.setFrameUsingName("home")
        window.setFrameAutosaveName("home")
    }

    func open(_ page: Page?) {
        if let page { model.page = page }
        model.system.check()
        model.isInView = true
        model.isOpen = true
        #if DEBUG
        for kind in Voice.Kind.allCases { Rehearsal.extras["voice \(kind)"] = { [model] in model.preferences.voice = kind } }
        for kind in Voice.Purr.allCases { Rehearsal.extras["purr \(kind)"] = { [model] in model.preferences.purr = kind } }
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

    func shut() { window.close() }

    /// Clicks on everything in the playground, with events that take the same way as those of a mouse, and says what happened.
    func clickThrough() {
        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, later: Bool = false) {
            guard let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: window.frame.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            if later { NSApp.postEvent(e, atStart: false) } else { window.sendEvent(e) }
        }
        func click(_ x: CGFloat, _ y: CGFloat) { send(.leftMouseUp, x, y, later: true); send(.leftMouseDown, x, y) }
        let table = model.playground.table, before = model.preferences.feel
        print("ball, files:", table.state)
        send(.leftMouseDown, 289, 230); print("pressed the ball:", table.state); send(.leftMouseUp, 289, 230); print("let go:", table.state)
        send(.leftMouseDown, 91, 180); print("pressed a file:", table.state); send(.leftMouseUp, 91, 180)
        for title in ["Duplicate", "Duplicate", "Throw Away", "Tidy Up"] { table.choose(title, at: NSPoint(x: 91, y: 180)); print("\(title):", table.state) }
        for y in stride(from: CGFloat(190), to: 240, by: 6) where model.playground.clicks == 0 { click(456, y) }
        print("clicks on the link:", model.playground.clicks)
        click(500, 341); print("the field is in use:", window.firstResponder is NSTextView)
        (window.firstResponder as? NSTextView)?.insertText("meow", replacementRange: NSRange(location: 0, length: 0)); RunLoop.main.run(until: Date() + 0.2); print("typed:", model.playground.words)
        for (name, x, y) in [("Film", 505, 560), ("Film again", 505, 560), ("Circle", 160, 560), ("Reset", 795, 435)] as [(String, CGFloat, CGFloat)] {
            if name == "Reset" { model.preferences.feel.chase = 0.3 }
            send(.leftMouseDown, x, y); send(.leftMouseUp, x, y)
            RunLoop.main.run(until: Date() + 0.3)
            print("\(name): film \(model.playground.isFilmOn), cat \(model.stage.activity), chase \(model.preferences.feel.chase)")
        }
        print("kept from last time: dot \(model.preferences.dotColor), feel \(before)")
        model.preferences.dotColor = Vec3(0.24, 0.55, 1); model.preferences.feel.turn = 1.3; model.preferences.feel.chase = 0.7
        fflush(stdout)
    }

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

    func windowDidChangeOcclusionState(_ notification: Notification) {
        #if DEBUG
        if Rehearsal.isOffstage || ProcessInfo.processInfo.environment["CAT_PAGES"] != nil { return }
        #endif
        model.isInView = window.occlusionState.contains(.visible)
    }

    func windowWillClose(_ notification: Notification) {
        model.isOpen = false
        Self.closeColors()
        NSApp.setActivationPolicy(.accessory)
        NSApp.hide(nil)  // gives the keyboard back to the app that had it before. The cat stays, because its windows cannot be hidden
    }
}

private struct HomeView: View {
    @ObservedObject var model: HomeWindow.Model
    @ObservedObject var stage: Stage
    @ObservedObject var preferences: Preferences

    var body: some View {
        let tr = preferences.strings
        VStack(spacing: 0) {
            ZStack {
                Choice(options: HomeWindow.Page.allCases.map { ($0, tr($0.rawValue)) }, chosen: model.page) { model.page = $0 }
                HStack {
                    Spacer()
                    Pill(tr(stage.isPausedByHand ? "Bring the cat back" : "Use the normal pointer")) { stage.set(.byHand, !stage.isPausedByHand) }
                        .help(tr("⌃⌥⌘P does the same from anywhere"))
                }
            }
            .padding(.horizontal, 32).padding(.top, 18)

            switch model.page {
            case .playground: PlaygroundPage(stage: stage, preferences: model.preferences, tiles: model.tiles, playground: model.playground)
            case .look: scrolling { LookPage(preferences: model.preferences, mirror: model.mirror, portraits: model.portraits) }
            case .settings: scrolling { SettingsPage(preferences: model.preferences, system: model.system, say: stage.say) }
            }
        }
        .environment(\.locale, Locale(identifier: tr.isChinese ? "zh-Hans" : "en"))
        .foregroundStyle(Style.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// For pages that may be taller than a small window.
    private func scrolling(@ViewBuilder _ page: () -> some View) -> some View {
        ScrollView(showsIndicators: false) { page().frame(maxWidth: .infinity) }
    }
}
