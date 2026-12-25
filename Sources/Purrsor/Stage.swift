import AppKit
import CatKit
import Combine
import QuartzCore

/// Runs the show: once per display frame it reads the pointer, moves the cat and draws it.
@MainActor final class Stage: NSObject, ObservableObject {
    /// Why the real pointer is being used instead of the cat.
    enum Pause: Hashable { case byHand, app, locked, displayAsleep, otherUser, screenSaver }

    let renderer: CatRenderer
    let preferences: Preferences
    let inputs = Inputs()
    private let pointer = SystemPointer()
    private let sounds = SoundPlayer()

    @Published private(set) var pauses: Set<Pause> = []
    /// The animation the cat is playing, for the home window's tiles.
    @Published private(set) var activity = Activity.rest
    enum Activity: Equatable { case rest, move, drag, load, nap, action(Clip) }

    private var cat: Cat
    private var yarn: YarnWindow?
    private var shaking = ShakeDetector()
    private var overlays: [Overlay] = []
    private var link: CADisplayLink?
    private var linkedDisplay: CGDirectDisplayID = 0
    /// How many frames are worth drawing.
    private enum Pace { case lively, resting, deepAsleep }
    private var pace = Pace.lively
    private var asleepSince: CFTimeInterval?
    private var wakeUp: Any?
    private var lastTarget: CFTimeInterval = 0, lastMove: CFTimeInterval = 0, lastFilmCheck: CFTimeInterval = 0
    private var at = CGPoint.zero
    private var frames = 0
    private var isMenuOpen = false, isFilmPlaying = false
    private var opacity: Float = 0
    private var effect: (clip: Clip, progress: Float, opacity: Float)?
    private var subscriptions: Set<AnyCancellable> = []
    private var tokens: [NSObjectProtocol] = []

    init(preferences: Preferences) throws {
        self.preferences = preferences
        renderer = try CatRenderer()
        at = CGEvent(source: nil)?.location ?? .zero
        cat = Cat(at: Vec2(Float(at.x), Float(at.y)))
        super.init()
        inputs.onEvent = { [weak self] event in
            #if DEBUG
            Rehearsal.note("\(event)")
            #endif
            self?.cat.handle(event)
        }
        inputs.onMenu = { [weak self] isOpen in
            #if DEBUG
            Rehearsal.note("menu open: \(isOpen)")
            #endif
            self?.isMenuOpen = isOpen
        }
        preferences.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.applyPreferences() }.store(in: &subscriptions)
        applyPreferences()
        watchTheSystem()
        rebuildOverlays()
        resumeIfPossible()
    }

    // MARK: Pausing

    var isPausedByHand: Bool { pauses.contains(.byHand) }

    func set(_ pause: Pause, _ on: Bool) {
        guard on != pauses.contains(pause) else { return }
        if on { pauses.insert(pause); stop() } else { pauses.remove(pause); resumeIfPossible() }
    }

    /// Gives the real pointer back. Safe to call at any time.
    func stop() {
        pointer.show()
        link?.invalidate()
        link = nil
        overlays.forEach { $0.close() }
        yarn?.isShown = false
    }

    private func resumeIfPossible() {
        guard pauses.isEmpty, link == nil else { return }
        at = CGEvent(source: nil)?.location ?? at
        cat.jump(to: Vec2(Float(at.x), Float(at.y)))
        inputs.skip()
        shaking.reset()
        opacity = 0
        frames = 0
        isMenuOpen = false
        isFilmPlaying = false
        lastMove = CACurrentMediaTime()
        overlays.forEach { $0.open() }
        yarn?.isShown = true
        startLink()
    }

    private func watchTheSystem() {
        func watch(_ center: NotificationCenter, _ name: String, _ body: @escaping @MainActor (Stage) -> Void) {
            tokens.append(center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { if let self { body(self) } } })
        }
        let distributed = DistributedNotificationCenter.default(), workspace = NSWorkspace.shared.notificationCenter
        watch(distributed, "com.apple.screenIsLocked") { $0.set(.locked, true) }
        watch(distributed, "com.apple.screenIsUnlocked") { $0.set(.locked, false) }
        watch(distributed, "com.apple.screensaver.didstart") { $0.set(.screenSaver, true) }
        watch(distributed, "com.apple.screensaver.didstop") { $0.set(.screenSaver, false) }
        watch(workspace, NSWorkspace.screensDidSleepNotification.rawValue) { $0.set(.displayAsleep, true) }
        watch(workspace, NSWorkspace.screensDidWakeNotification.rawValue) { $0.set(.displayAsleep, false) }
        watch(workspace, NSWorkspace.sessionDidResignActiveNotification.rawValue) { $0.set(.otherUser, true) }
        watch(workspace, NSWorkspace.sessionDidBecomeActiveNotification.rawValue) { $0.set(.otherUser, false) }
        watch(workspace, NSWorkspace.didActivateApplicationNotification.rawValue) { $0.checkFrontApp() }
        watch(workspace, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification.rawValue) { $0.applyPreferences() }
        watch(.default, NSApplication.didChangeScreenParametersNotification.rawValue) { $0.rebuildOverlays() }
    }

    private func checkFrontApp() {
        set(.app, NSWorkspace.shared.frontmostApplication?.bundleIdentifier.map(preferences.pausedApps.contains) ?? false)
    }

    private func applyPreferences() {
        cat.coat = preferences.coat
        cat.size = Float(preferences.size)
        cat.naps = preferences.naps
        cat.calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        sounds.isOn = preferences.sounds
        if preferences.yarn, yarn == nil {
            yarn = YarnWindow(near: at)
            yarn?.isShown = pauses.isEmpty
        } else if !preferences.yarn, let ball = yarn {
            ball.isShown = false
            yarn = nil
        }
        checkFrontApp()
    }

    // MARK: Displays

    private func rebuildOverlays() {
        overlays.forEach { $0.close() }
        overlays = NSScreen.screens.compactMap { screen in
            (screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID).map { Overlay(screen: screen, display: $0, renderer: renderer) }
        }
        yarn?.screensChanged()
        guard pauses.isEmpty else { return }
        overlays.forEach { $0.open() }
        if link != nil { startLink() }
    }

    /// Follows the refresh rate of the display the pointer is on.
    private func startLink() {
        link?.invalidate()
        let display = overlays.first { $0.bounds.contains(at) }?.display ?? CGMainDisplayID()
        let screen = NSScreen.screens.first { $0.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID == display } ?? NSScreen.main
        linkedDisplay = display
        lastTarget = 0
        link = screen?.displayLink(target: self, selector: #selector(tick))
        set(.lively)
        link?.add(to: .main, forMode: .common)
    }

    private func set(_ pace: Pace) {
        self.pace = pace
        link?.preferredFrameRateRange = switch pace {
        case .lively: CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        case .resting: CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        case .deepAsleep: CAFrameRateRange(minimum: 8, maximum: 15, preferred: 12)
        }
        // The dot has to follow the hand at once, and with fewer frames the first movement would be noticed late, so listen for it. This costs nothing while the mouse lies still.
        if pace != .lively, wakeUp == nil {
            wakeUp = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] _ in MainActor.assumeIsolated { self?.set(.lively) } }
        } else if pace == .lively, let monitor = wakeUp {
            NSEvent.removeMonitor(monitor)
            wakeUp = nil
        }
    }

    // MARK: Every frame

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let dt = lastTarget > 0 ? Float(link.targetTimestamp - lastTarget) : 1 / 120
        lastTarget = link.targetTimestamp

        #if DEBUG
        let started = CACurrentMediaTime()
        let p = Rehearsal.shared?.pointer(at: link.targetTimestamp, stage: self) ?? CGEvent(source: nil)?.location ?? at
        #else
        let p = CGEvent(source: nil)?.location ?? at
        #endif
        if p != at {
            at = p
            lastMove = now
            if CGEventSource.buttonState(.combinedSessionState, button: .left) { shaking.reset() } else if let shake = shaking.moved(to: Vec2(Float(p.x), Float(p.y)), at: now) { cat.handle(.shake(hard: shake == .hard)) }
        }
        #if DEBUG
        let isReal = Rehearsal.shared == nil
        #else
        let isReal = true
        #endif
        if isReal {
            inputs.poll(now: now)
            let isNew = pointer.updateGlyph(now: now)
            #if DEBUG
            if isNew { Rehearsal.note("shape: \(pointer.glyph.map { "\($0.size), text: \($0.isText)" } ?? "plain")") }
            #else
            _ = isNew
            #endif
        }
        let isOverText = pointer.glyph?.isText == true
        cat.shrink = isMenuOpen || isOverText ? 0.52 : 1  // the original's cat is this much smaller over menus
        cat.step(dt, pointer: Vec2(Float(p.x), Float(p.y)))
        for cue in cat.takeCues() { sounds.play(cue) }
        updateEffect(dt)

        // Out of the way while someone types where the pointer is, or watches a film: macOS hides its own pointer then, too.
        if now - lastFilmCheck > 2, now - lastMove > 3 {
            lastFilmCheck = now
            isFilmPlaying = overlays.first { $0.bounds.contains(p) }.map { Inputs.isPlayingFullScreen(on: $0.bounds) } ?? false
        } else if now - lastMove < 0.1 {
            isFilmPlaying = false
        }
        let isTyping = isOverText && inputs.lastKey > lastMove
        opacity += ((isTyping || isFilmPlaying ? 0 : 1) - opacity) * (1 - exp(-dt * 12))

        // Everything that moves in this frame reaches the screen together.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        yarn?.step(dt, pointer: p)
        draw(at: p)
        CATransaction.commit()
        // The real pointer goes away only once the cat can be seen.
        frames += 1
        #if DEBUG
        if let rehearsal = Rehearsal.shared {
            rehearsal.record(link, cat: cat, dt: dt, cost: CACurrentMediaTime() - started, activity: activity, yarn: yarn?.at ?? .zero)
        } else if frames > 2 { pointer.keepHidden() }
        #else
        if frames > 2 { pointer.keepHidden() }
        #endif

        publishActivity()
        let isResting = cat.isResting && !(yarn?.isMoving ?? false) && effectIsCalm && (opacity > 0.99 || opacity < 0.01)
        asleepSince = cat.isAsleep && isResting ? asleepSince ?? now : nil
        let wanted: Pace = !isResting ? .lively : now - (asleepSince ?? now) > 15 ? .deepAsleep : .resting
        if wanted != pace { set(wanted) }
        if !overlays.isEmpty, let here = overlays.first(where: { $0.bounds.contains(p) }), here.display != linkedDisplay { startLink() }
    }

    private var effectIsCalm: Bool { effect == nil || effect?.clip == .sleep }

    /// Fades effects in and out, so that interrupting the cat does not make them vanish in one frame.
    private func updateEffect(_ dt: Float) {
        let clip = cat.clip, progress = cat.progress
        if Effects.visible(in: clip, at: progress) {
            let same = effect?.clip == clip
            effect = (clip, progress, min(1, (same ? effect!.opacity : 0) + dt * (clip == .sleep ? 2 : 14)))
        } else if let e = effect {
            effect = e.opacity - dt * 10 > 0 ? (e.clip, e.progress, e.opacity - dt * 10) : nil
        }
    }

    private func draw(at p: CGPoint) {
        let dot: Float = switch preferences.dot { case .automatic: cat.dot; case .always: 1; case .never: 0 }
        let scene = Overlay.Scene(cat: cat.frame, ground: CGPoint(x: CGFloat(cat.position.x), y: CGFloat(cat.position.y)), scale: CGFloat(cat.scale), largest: max(CGFloat(cat.scale), CGFloat(Cat.standardScale) * preferences.size) * 1.02,
                                  effect: effect, pointer: p, dot: dot, dotSize: Laser.scale(for: preferences.size), glyph: pointer.glyph, opacity: opacity < 0.01 ? 0 : opacity)
        overlays.forEach { $0.show(scene) }
    }

    private func publishActivity() {
        let now: Activity = switch cat.clip {
        case .idle: .rest
        case .walk, .run: cat.isDragging ? .drag : .move
        case .stretch: .drag
        case .loading: .load
        case .sit, .lieDown, .sleep: .nap
        default: .action(cat.clip)
        }
        if now != activity { activity = now }
    }

    #if DEBUG
    func rehearse(_ event: Cat.Event) { cat.handle(event) }
    func rehearse(over cursor: NSCursor?) { pointer.rehearse(cursor) }
    func rehearse(holding on: Bool) {
        Rehearsal.holdsButton = on
        if on { yarn?.rehearsePress() }
        cat.handle(on ? .press(.left) : .release)
    }
    #endif

    /// Plays one of the cat's animations, for the home window.
    func perform(_ clip: Clip) {
        if clip == .loading {
            cat.handle(.loading(true))
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.cat.handle(.loading(false)) }
        } else {
            cat.handle(.perform(clip))
        }
    }
}
