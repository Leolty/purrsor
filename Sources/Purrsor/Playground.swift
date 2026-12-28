import AppKit
import CatKit
import simd
import SwiftUI

/// What the things in the playground have to remember.
@MainActor final class Playground: ObservableObject {
    /// What was typed into the field.
    @Published var words = ""
    /// How often the link was clicked.
    @Published var clicks = 0
    /// Whether a film is said to be running.
    @Published private(set) var isFilmOn = false

    let table: Table
    private let stage: Stage
    private var wasAway = false
    private var watch: Any?

    init(stage: Stage) {
        self.stage = stage
        table = Table()
        // The film is over when whoever watches it has moved the mouse again.
        watch = stage.activities.sink { [weak self] now in
            guard let self, isFilmOn else { return }
            if now == .away { wasAway = true } else if wasAway { DispatchQueue.main.async { self.setFilm(false) } }
        }
    }

    func setFilm(_ isOn: Bool) {
        wasAway = false
        isFilmOn = isOn
        stage.pretendsFilm = isOn
    }

    func start() { table.start() }
    func stop() { table.stop(); if isFilmOn { setFilm(false) } }
}

/// A table with a ball of yarn and two files that can be dragged about. The files are made up, and nothing that happens to them touches the Mac.
@MainActor final class Table: NSView {
    /// A picture of a file with its name below. The table moves it.
    fileprivate final class File: NSView {
        static let size = NSSize(width: 76, height: 78)
        // Keep the English name as the identity used by Duplicate and Tidy Up.
        let name: String
        private let displayName: (L10n) -> String
        private let icon = NSImageView(), label = NSTextField(labelWithString: ""), back = CALayer(), plate = CALayer()
        var isChosen = false { didSet { show() } }

        init(_ name: String, displayName: ((L10n) -> String)? = nil) {
            self.name = name
            self.displayName = displayName ?? { $0(name) }
            super.init(frame: NSRect(origin: .zero, size: File.size))
            wantsLayer = true
            back.backgroundColor = CGColor(gray: 0, alpha: 0.08)
            back.cornerRadius = 8
            back.frame = CGRect(x: 11, y: 22, width: 54, height: 54)
            plate.cornerRadius = 4
            layer?.addSublayer(back)
            layer?.addSublayer(plate)
            icon.image = NSWorkspace.shared.icon(for: .plainText)
            icon.imageScaling = .scaleProportionallyUpOrDown
            icon.frame = NSRect(x: 14, y: 25, width: 48, height: 48)
            label.font = .systemFont(ofSize: 11)
            addSubview(icon)
            addSubview(label)
            show()
            setAccessibilityElement(true)
            setAccessibilityRole(.image)
        }
        required init?(coder: NSCoder) { nil }

        func localize(_ tr: L10n) {
            label.stringValue = displayName(tr)
            label.sizeToFit()
            label.setFrameOrigin(NSPoint(x: (File.size.width - label.frame.width) / 2, y: 3))
            plate.frame = label.frame.insetBy(dx: -3, dy: -1)
            setAccessibilityLabel(tr("%@, a made-up file", label.stringValue))
        }

        private func show() {
            back.isHidden = !isChosen
            plate.backgroundColor = isChosen ? NSColor.controlAccentColor.cgColor : nil
            label.textColor = isChosen ? .white : NSColor(Style.ink)
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }  // clicks are for the table
    }

    private enum Held { case ball, file(File, NSSize) }

    private let ball = BallPicture()
    private var yarn = Yarn(at: .zero, bounds: .zero)
    private var files: [File] = []
    private var held: Held?, pressedAt = NSPoint.zero, hasMoved = false, sincePress: Float = 0, batIn: Float?
    private var link: CADisplayLink?, last: CFTimeInterval = 0
    private var isLaidOut = false, laidOut = NSSize.zero
    var strings = L10n() {
        didSet {
            guard strings != oldValue else { return }
            localize()
        }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(ball.layer)
        ball.layer.zPosition = 1
        localize()
    }
    required init?(coder: NSCoder) { nil }

    private func localize() {
        setAccessibilityLabel(strings("A table with a ball of yarn and two made-up files"))
        files.forEach { $0.localize(strings) }
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Every frame

    func start() {
        guard link == nil else { return }
        last = 0
        link = displayLink(target: self, selector: #selector(tick))
        #if DEBUG
        if Rehearsal.isOffstage { link = NSScreen.main?.displayLink(target: self, selector: #selector(tick)) }  // a window without a screen has none
        #endif
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
    }

    func stop() { link?.invalidate(); link = nil; held = nil; yarn.release() }

    /// The ball's y points down.
    private func down(_ p: NSPoint) -> Vec2 { Vec2(Float(p.x), Float(bounds.height - p.y)) }

    override func layout() {
        super.layout()
        guard bounds.width > 0 else { return }
        yarn.bounds = Vec4(0, 0, Float(bounds.width), Float(bounds.height))
        if !isLaidOut {
            isLaidOut = true
            tidy(isSudden: true)
        } else if bounds.size != laidOut {
            // Everything keeps its distance from the top left corner, unless that is no longer on the table.
            for file in files { place(file, at: NSPoint(x: file.frame.minX, y: file.frame.minY + bounds.height - laidOut.height)) }
        }
        laidOut = bounds.size
        ball.forget()
        draw()
        wake()
    }

    @objc private func tick(_ link: CADisplayLink) {
        let dt = last > 0 ? Float(min(0.05, link.targetTimestamp - last)) : 1 / 120
        last = link.targetTimestamp
        guard let window else { return }
        sincePress += dt
        if let held {
            #if DEBUG
            let at = Rehearsal.shared?.at(in: window) ?? window.mouseLocationOutsideOfEventStream
            #else
            let at = window.mouseLocationOutsideOfEventStream
            #endif
            let p = convert(at, from: nil)
            if hypot(p.x - pressedAt.x, p.y - pressedAt.y) > 3 { hasMoved = true }
            if hasMoved {
                switch held {
                case .ball: yarn.drag(to: down(p))
                case .file(let file, let grip): place(file, at: NSPoint(x: p.x - grip.width, y: p.y - grip.height))
                }
            }
        }
        if let t = batIn {
            batIn = t - dt > 0 ? t - dt : nil
            if batIn == nil { yarn.bat(YarnWindow.push()) }
        }
        yarn.step(dt)
        draw()
        if held == nil, batIn == nil, !yarn.isMoving { link.isPaused = true }
    }

    /// Frames are only needed while something moves.
    private func wake() {
        guard let link, link.isPaused else { return }
        last = 0
        link.isPaused = false
    }

    private func draw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ball.draw(yarn, from: .zero, height: bounds.height, pixels: window?.backingScaleFactor ?? 2)
        CATransaction.commit()
    }

    // MARK: The mouse

    private func file(at p: NSPoint) -> File? { files.last { $0.frame.insetBy(dx: 8, dy: 0).contains(p) } }
    private func isOnBall(_ p: NSPoint) -> Bool { simd_distance(down(p), yarn.position) < Yarn.radius + 4 }

    override func mouseDown(with event: NSEvent) { press(convert(event.locationInWindow, from: nil)) }
    override func mouseUp(with event: NSEvent) { release() }

    private func press(_ p: NSPoint) {
        wake()
        pressedAt = p
        hasMoved = false
        sincePress = 0
        if isOnBall(p) {
            choose(nil)
            yarn.grab(at: down(p))
            held = .ball
        } else if let file = file(at: p) {
            choose(file)
            addSubview(file)  // on top of the others
            held = .file(file, NSSize(width: p.x - file.frame.minX, height: p.y - file.frame.minY))
        } else {
            choose(nil)
        }
    }

    private func release() {
        if case .ball = held {
            yarn.release()
            if !hasMoved { batIn = max(0, 0.18 - sincePress) }  // the paw lands this long after a click
        }
        held = nil
    }

    private func choose(_ file: File?) { for f in files { f.isChosen = f === file } }

    /// Whole pixels keep the name sharp.
    private func place(_ file: File, at p: NSPoint) {
        let x = min(max(p.x, -8), bounds.width - File.size.width + 8), y = min(max(p.y, 0), bounds.height - File.size.height)
        file.setFrameOrigin(backingAlignedRect(NSRect(x: x, y: y, width: 1, height: 1), options: .alignAllEdgesNearest).origin)
    }

    // MARK: The menu

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = convert(event.locationInWindow, from: nil), menu = NSMenu()
        if let file = file(at: p), !isOnBall(p) {
            choose(file)
            menu.addItem(MainMenu.Item(strings("Duplicate")) { [weak self] in self?.duplicate(file) })
            menu.addItem(MainMenu.Item(strings("Throw Away")) { [weak self] in self?.throwAway(file) })
            menu.addItem(.separator())
        }
        menu.addItem(MainMenu.Item(strings("Tidy Up")) { [weak self] in self?.tidy(isSudden: false) })
        return menu
    }

    private func duplicate(_ file: File) {
        guard files.count < 8 else { return NSSound.beep() }
        let stem = file.name.replacingOccurrences(of: ".txt", with: "").components(separatedBy: " ")[0]
        var n = 2
        while files.contains(where: { $0.name == "\(stem) \(n).txt" }) { n += 1 }
        let copy = File("\(stem) \(n).txt") { [n] tr in tr("\(stem) %@.txt", String(n)) }
        add(copy)
        place(copy, at: NSPoint(x: file.frame.minX + 22, y: file.frame.minY - 16))
        choose(copy)
    }

    private func throwAway(_ file: File) {
        files.removeAll { $0 === file }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            file.animator().alphaValue = 0
        } completionHandler: { MainActor.assumeIsolated { file.removeFromSuperview() } }
    }

    private func add(_ file: File) { file.localize(strings); files.append(file); addSubview(file) }

    /// Two files on the left and the ball on the right, as in the beginning.
    private func tidy(isSudden: Bool) {
        for name in ["meow.txt", "nap plans.txt"] where !files.contains(where: { $0.name == name }) { add(File(name)) }
        for extra in files where !["meow.txt", "nap plans.txt"].contains(extra.name) { throwAway(extra) }
        files.sort { a, _ in a.name == "meow.txt" }
        choose(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = isSudden ? 0 : 0.25
            for (i, file) in files.enumerated() {
                let to = NSPoint(x: 22 + CGFloat(i) * 88, y: bounds.height - File.size.height - 20)
                if isSudden { file.setFrameOrigin(to) } else { file.animator().setFrameOrigin(to) }
            }
        }
        let middle = Vec2(Float(bounds.width) * 0.74, Float(bounds.height) * 0.42)
        yarn = Yarn(at: middle, bounds: yarn.bounds)
        ball.forget()
        wake()
    }

    /// Rolls the ball a little, to show what can be dragged.
    func nudge() { yarn.bat(YarnWindow.push() * 0.7); wake() }

    #if DEBUG
    /// The same as the mouse button, for a scripted pointer.
    func rehearsePress() { if let window, let at = Rehearsal.shared?.at(in: window) { press(convert(at, from: nil)) } }
    func rehearseRelease() { release() }
    var state: String { "\(files.map(\.name)) chosen \(files.filter(\.isChosen).map(\.name)) held \(held.map { if case .ball = $0 { "ball" } else { "file" } } ?? "nothing")" }
    /// Chooses something from the menu that a right click opens. The point is in the window, with y pointing down.
    func choose(_ title: String, at p: NSPoint) {
        guard let window, let e = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: p.x, y: window.frame.height - p.y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1),
              let menu = window.contentView?.hitTest(e.locationInWindow)?.menu(for: e), let i = menu.items.firstIndex(where: { $0.title == strings(title) }) else { return print("no such thing in the menu") }
        menu.performActionForItem(at: i)
    }
    #endif
}

struct TableView: NSViewRepresentable {
    let table: Table
    let strings: L10n
    func makeNSView(context: Context) -> Table { table }
    func updateNSView(_ view: Table, context: Context) { view.strings = strings }
}

/// A few words to read and select, with a link that leads nowhere.
struct Letter: NSViewRepresentable {
    private final class Words: NSTextView {
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var onClick: () -> Void = {}
        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool { onClick(); return true }
    }

    let tr: L10n, clicks: Int, onClick: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSTextView {
        let view = Words(frame: .zero)
        view.isEditable = false
        view.isVerticallyResizable = false
        view.autoresizingMask = [.width, .height]
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.delegate = context.coordinator
        view.linkTextAttributes = [.foregroundColor: NSColor(red: 0.05, green: 0.36, blue: 0.78, alpha: 1), .underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        context.coordinator.onClick = onClick
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        style.paragraphSpacing = 7
        let plain: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor(Style.ink), .paragraphStyle: style]
        let count = clicks == 0 ? tr("This one leads nowhere.") : clicks == 1 ? tr("You have clicked it once.") : tr("You have clicked it %@ times.", String(clicks))
        let link = tr("a link")
        let line = tr("Over %@ it gets a ring. %@", link, count)
        let paragraph = NSMutableAttributedString(string: line, attributes: plain)
        let range = (line as NSString).range(of: link)
        if range.location != NSNotFound { paragraph.addAttribute(.link, value: "purrsor:nowhere", range: range) }
        let text = NSMutableAttributedString(string: tr("Over words like these, the dot sits on an I-beam. Select a few: your cat only grabs things.") + "\n", attributes: plain)
        text.append(paragraph)
        if view.string != text.string { view.textStorage?.setAttributedString(text) }
    }
}
