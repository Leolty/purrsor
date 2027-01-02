import AppKit
import CatKit
import Combine
import QuartzCore

/// Runs the show: once per display frame it reads the pointer, moves the cat and draws it.
@MainActor final class Stage: NSObject, ObservableObject {
    /// Why the real pointer is being used instead of the cat.
    enum Pause: Hashable { case byHand, app, screenshot, locked, displayAsleep, otherUser, screenSaver }

    let renderer: CatRenderer
    let preferences: Preferences
    let inputs = Inputs()
    private let pointer = SystemPointer()
    private let sounds = SoundPlayer()

    @Published private(set) var pauses: Set<Pause> = []
    /// The animation the cat is playing, for the home window's tiles.
    private(set) var activity = Activity.rest { didSet { activities.send(activity) } }
    /// Tells when that changes. The window itself isn't told, because it would be laid out again every time.
    let activities = PassthroughSubject<Activity, Never>()
    enum Activity: Equatable {
        case rest, move, drag, load, nap, action(Clip)
        /// Out of sight, because someone types or watches a film.
        case away
    }
    /// Behaves as if a film filled the screen, for the playground.
    var pretendsFilm = false { didSet { presence.isWatching = pretendsFilm } }

    private var cat: Cat
    private var yarn: YarnWindow?
    private var playing = PlayDetector()
    private var overlays: [Overlay] = []
    private var link: CADisplayLink?
    private var linkedDisplay: CGDirectDisplayID = 0
    /// How many frames are worth drawing.
    private enum Pace { case lively, resting, deepAsleep }
    private var pace = Pace.lively
    private var asleepSince: CFTimeInterval?
    private var wakeUp: Any?
    private var lastTarget: CFTimeInterval = 0, lastCheck: CFTimeInterval = 0
    private var at = CGPoint.zero
    private var frames = 0
    private var isMenuOpen = false
    /// What the cat is waiting for, with a spinner on its forehead.
    private enum Wait { case appStarts, appIsStuck }
    private var waits: Set<Wait> = [] { didSet { if waits.isEmpty != oldValue.isEmpty { cat.handle(.loading(!waits.isEmpty)) } } }
    private var presence: Presence
    private var camera = Camera(), cameraTimer: Timer?
    /// Whether pictures of the screen leave the cat out at the moment.
    private var isUnseen = false { didSet { if isUnseen != oldValue { hideFromPictures() } } }
    /// Where the Mac's own pointer is needed, because the cat would be out of sight below a window.
    private var covers = Covers()
    private var isCovered = false
    private var laser = Laser(), picture: SystemPointer.Picture?
    private var catOpacity: Float = 0, laserOpacity: Float = 0
    private var effect: (clip: Clip, progress: Float, opacity: Float)?
    private var subscriptions: Set<AnyCancellable> = []
    private var tokens: [NSObjectProtocol] = []

    /// - Parameter isPaused: leaves the pointer alone, for pictures of the window.
    init(preferences: Preferences, isPaused: Bool = false) throws {
        self.preferences = preferences
        if isPaused { pauses = [.otherUser] }
        renderer = try CatRenderer()
        at = CGEvent(source: nil)?.location ?? .zero
        cat = Cat(at: Vec2(Float(at.x), Float(at.y)))
        presence = Presence(at: Vec2(Float(at.x), Float(at.y)), time: CACurrentMediaTime())
        super.init()
        inputs.onEvent = { [weak self] event in
            #if DEBUG
            Rehearsal.note("\(event)")
            #endif
            self?.presence.usedMouse(for: event, at: CACurrentMediaTime())
            self?.cat.handle(event)
        }
        inputs.onLaunch = { [weak self] in self?.wait(for: .appStarts, $0) }
        inputs.onKey = { [weak self] in self?.presence.pressedKey(at: CACurrentMediaTime(), isShortcut: $0) }
        inputs.onMenu = { [weak self] isOpen in
            #if DEBUG
            Rehearsal.note("menu open: \(isOpen)")
            #endif
            self?.isMenuOpen = isOpen
            self?.lastCheck = CACurrentMediaTime()  // it takes a moment to appear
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
        cat.yard = yard
        cat.jump(to: Vec2(Float(at.x), Float(at.y)))
        inputs.skip()
        playing.reset()
        catOpacity = 0
        laserOpacity = 0
        frames = 0
        isMenuOpen = false
        waits = []
        covers.forget()
        isCovered = false
        presence = Presence(at: Vec2(Float(at.x), Float(at.y)), time: CACurrentMediaTime())
        overlays.forEach { $0.open() }
        yarn?.isShown = true
        startLink()
    }

    /// Leaves the choice of a region or a window to the Mac's own pointer, and comes back afterwards.
    private func makeWay() {
        #if DEBUG
        Rehearsal.note("makes way for a screenshot")
        #endif
        set(.screenshot, true)
        cameraTimer?.invalidate()
        cameraTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.comeBackAfterScreenshot() } }
    }

    private func comeBackAfterScreenshot() {
        let now = CACurrentMediaTime()
        _ = pointer.update(now: now)
        camera.watch(pointer.look, at: now)
        guard !camera.isGone(at: now) else { return }
        #if DEBUG
        Rehearsal.note("comes back after a screenshot")
        #endif
        cameraTimer?.invalidate()
        cameraTimer = nil
        isUnseen = camera.isUnseen(at: now)
        set(.screenshot, false)
    }

    private func hideFromPictures() {
        let type: NSWindow.SharingType = isUnseen && !Camera.wantsPointer ? .none : .readOnly
        #if DEBUG
        Rehearsal.note("in pictures: \(type == .readOnly)")
        #endif
        overlays.forEach { $0.sharing = type }
        yarn?.sharing = type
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
        dress()
        sounds.use(preferences.pet, preferences.voice, preferences.purr) { [weak self] in self?.say($0) }
        cat.size = Float(preferences.size)
        cat.naps = preferences.naps
        cat.feel = preferences.feel
        laser.color = preferences.dotColor
        laser.edgeColor = preferences.edgeColor
        laser.edgeStyle = preferences.edgeStyle
        pointer.colors = (laser.ink, laser.rim)
        cat.keepsMarkInView = preferences.dotOnTop
        presence.hidesWhileTyping = preferences.hidesWhileTyping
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

    private var isMeasuring = false
    /// Gives the cat the chosen look. A new shape has to be measured first, which would cost a few frames, so that happens in the background.
    private func dress() {
        let pet = preferences.pet
        guard pet != cat.pet, !isMeasuring else { return }
        if pet.shape == cat.pet.shape { cat.pet = pet; return }
        isMeasuring = true
        Task.detached(priority: .userInitiated) {
            _ = Berth.of(pet)
            await MainActor.run { [weak self] in
                self?.isMeasuring = false
                self?.cat.pet = pet
                self?.dress()  // it may have changed again in the meantime
            }
        }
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

    /// The display the pointer is on.
    private var here: Overlay? { overlays.first { $0.bounds.contains(at) } }

    private var yard: (min: Vec2, max: Vec2)? {
        here.map { (Vec2(Float($0.bounds.minX), Float($0.bounds.minY)), Vec2(Float($0.bounds.maxX), Float($0.bounds.maxY))) }
    }

    /// Follows the refresh rate of the display the pointer is on.
    private func startLink() {
        link?.invalidate()
        let display = here?.display ?? CGMainDisplayID()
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
            presence.moved(to: Vec2(Float(p.x), Float(p.y)), at: now)
            covers.moved()
            if CGEventSource.buttonState(.combinedSessionState, button: .left) { playing.reset() } else if let play = playing.moved(to: Vec2(Float(p.x), Float(p.y)), at: now) { cat.handle(play == .circle ? .circle : .pet) }
        }
        #if DEBUG
        let isReal = Rehearsal.shared == nil
        #else
        let isReal = true
        #endif
        if isReal {
            inputs.poll()
            let isNew = pointer.update(now: now)
            #if DEBUG
            if isNew { Rehearsal.note("pointer: \(pointer.look.name)") }
            #else
            _ = isNew
            #endif
            camera.watch(pointer.look, at: now)
            isUnseen = camera.isUnseen(at: now)
            if camera.isGone(at: now) { makeWay(); return }
        }
        let laserChanges = laser.step(dt, towards: shape)
        checkNowAndThen(now)
        checkCovers(now)
        cat.shrink = isMenuOpen ? 0.52 : 1
        cat.yard = yard
        cat.isOverText = if case .beam = pointer.look { true } else { false }
        cat.pointerWidth = Float(laser.width(picture: picture?.width ?? 0) * pointer.size)
        cat.step(dt, pointer: Vec2(Float(p.x), Float(p.y)))
        for cue in cat.takeCues() { sounds.play(cue) }
        updateEffect(dt)

        // Both go together. When the mouse moves again the mark is back at once, so that it is clear where it is, and the cat follows.
        let isHidden = presence.isHidden(at: now) || isCovered
        catOpacity += ((isHidden ? 0 : 1) - catOpacity) * (1 - exp(-dt * 18))
        laserOpacity += ((isHidden ? 0 : 1) - laserOpacity) * (1 - exp(-dt * (isHidden ? 18 : 70)))

        #if DEBUG
        Rehearsal.report(cat, at: p, isHidden: isHidden, opacity: catOpacity)
        #endif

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
        } else if isCovered { pointer.show() } else if frames > 2 { pointer.keepHidden() }
        #else
        if isCovered { pointer.show() } else if frames > 2 { pointer.keepHidden() }
        #endif

        publishActivity(isHidden: isHidden)
        let isResting = cat.isResting && !(yarn?.isMoving ?? false) && effectIsCalm && !laserChanges && (catOpacity > 0.99 || catOpacity < 0.01)
        asleepSince = cat.isAsleep && isResting ? asleepSince ?? now : nil
        let wanted: Pace = !isResting ? .lively : now - (asleepSince ?? now) > 15 ? .deepAsleep : .resting
        if wanted != pace { set(wanted) }
        if let here, here.display != linkedDisplay { startLink() }
    }

    /// What the mark should look like, going by the Mac's own pointer.
    private var shape: Laser.Shape {
        switch pointer.look {
        case .arrow, .nothing: return .dot
        case .hand: return .target
        case .beam: return .beam
        case .picture(let p):
            picture = p  // kept until it has faded away
            return .picture
        }
    }

    /// Things that take a little longer to find out and need not be known at once.
    private func checkNowAndThen(_ now: CFTimeInterval) {
        presence.isBlank = if case .nothing = pointer.look { true } else { false }
        guard now - lastCheck > 1 else { return }
        lastCheck = now
        let p = at, screen = presence.rest(at: now) > 2 ? here?.bounds : nil, hadMenu = isMenuOpen
        Task.detached(priority: .utility) {
            let findings = Desk.look(at: p, filmOn: screen)
            await MainActor.run { [weak self] in
                // Something may have happened while it was looking. Then the next look will do.
                guard let self, lastCheck == now, pauses.isEmpty else { return }
                presence.isWatching = pretendsFilm || findings.isWatching
                if hadMenu, !findings.hasMenu { isMenuOpen = false }
                camera.check(findings.hasCamera, at: now)
                wait(for: .appIsStuck, findings.isStuck)
            }
        }
    }

    /// The cat can't be above every window. Where it isn't, the Mac's own pointer comes back.
    private func checkCovers(_ now: CFTimeInterval) {
        let isNow = covers.contain(at)
        if isNow != isCovered {
            isCovered = isNow
            #if DEBUG
            Rehearsal.note("covered: \(isNow)")
            #endif
        }
        guard let window = here?.window, window != 0, covers.shouldLook(at: now) else { return }
        let displays = overlays.map(\.bounds)
        Task.detached(priority: .utility) {
            let above = Desk.windows(above: window)
            #if DEBUG
            DispatchQueue.main.async { MainActor.assumeIsolated { Rehearsal.note("above \(window): \(above.map { "\($0)" })") } }
            #endif
            await MainActor.run { [weak self] in self?.covers.found(above, displays: displays, pointerLayer: Int(CGWindowLevelForKey(.cursorWindow))) }
        }
    }

    private func wait(for what: Wait, _ on: Bool) {
        guard on != waits.contains(what) else { return }
        #if DEBUG
        Rehearsal.note("waits: \(what) \(on)")
        #endif
        if on { waits.insert(what) } else { waits.remove(what) }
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
        // Whoever has turned the dot off still has to see what it turns into over text or at the edge of a window.
        let seen = max(dot, laser[.beam], laser[.picture], preferences.dot == .never ? 0 : laser[.target])
        let largest = max(CGFloat(cat.scale), CGFloat(Cat.standardScale) * preferences.size) * 1.02
        let scene = Overlay.Scene(cat: cat.frame, box: cat.longBox, part: cat.isLong ? cat.longBox : cat.box, ground: CGPoint(x: CGFloat(cat.position.x), y: CGFloat(cat.position.y)), scale: CGFloat(cat.scale), largest: largest,
                                  effect: effect, opacity: catOpacity, pointer: p, laser: laser, isLaserOnTop: preferences.dotOnTop, laserSize: pointer.size, laserOpacity: laserOpacity * seen, picture: picture)
        overlays.forEach { $0.show(scene) }
    }

    private func publishActivity(isHidden: Bool) {
        var now: Activity = switch cat.clip {
        case .idle: .rest
        case .walk, .run: cat.isDragging ? .drag : .move
        case .stretch: .drag
        case .loading: .load
        case .sit, .lieDown, .sleep: .nap
        default: .action(cat.clip)
        }
        if isHidden { now = .away }
        if now != activity { activity = now }
    }

    #if DEBUG
    func rehearse(_ event: Cat.Event) { cat.handle(event) }
    func rehearse(over cursor: NSCursor) { pointer.rehearse(cursor) }
    func rehearse(blank: Bool) { pointer.rehearse(blank ? .nothing : .arrow) }
    func rehearse(menu isOpen: Bool) { isMenuOpen = isOpen; lastCheck = CACurrentMediaTime() + 5 }
    func rehearseKey() { presence.pressedKey(at: CACurrentMediaTime(), isShortcut: false) }
    func rehearse(holding on: Bool) {
        Rehearsal.holdsButton = on
        if on { yarn?.rehearsePress() }
        cat.handle(on ? .press(.left) : .release)
    }
    #endif

    /// Lets its voice be heard, even while the normal pointer is shown.
    func say(_ cue: Cat.Cue) { if pauses.isEmpty { perform(cue == .meow ? .meow : .purr) } else { sounds.play(cue) } }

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
