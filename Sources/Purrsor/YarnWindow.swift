import AppKit
import CatKit

/// The ball in a layer of its own, which is drawn again only when something about it has changed.
@MainActor final class BallPicture {
    let layer = CALayer()
    private var pages: Pages?
    private var drawnFor: Vec2?

    init() {
        layer.anchorPoint = .zero
        layer.bounds.size = CGSize(width: CGFloat(Yarn.reach) * 2 + 2, height: CGFloat(Yarn.reach) * 2 + 2)
    }

    func forget() { drawnFor = nil }

    /// Call inside a transaction with actions disabled.
    /// - Parameters:
    ///   - origin: the top left corner of the layer around it, in the ball's coordinates.
    ///   - height: how high that layer is. Its y points up.
    func draw(_ yarn: Yarn, from origin: CGPoint, height: CGFloat, pixels: CGFloat) {
        guard drawnFor != yarn.position || yarn.isMoving else { return }
        drawnFor = yarn.position
        let reach = CGFloat(Yarn.reach), side = Int(layer.bounds.width * pixels)
        if pages?.width != side { pages = Pages(width: side, height: side) }
        // The layer sits on whole pixels and the rest is drawn, so that a slowly rolling ball stays smooth and sharp.
        let x = (CGFloat(yarn.position.x) - origin.x) * pixels, y = (CGFloat(yarn.position.y) - origin.y) * pixels
        let left = (x - reach * pixels).rounded(.down), top = (y - reach * pixels).rounded(.down)
        layer.contentsScale = pixels
        layer.position = CGPoint(x: left / pixels, y: height - top / pixels - layer.bounds.height)
        let picture = pages?.draw { c in
            c.translateBy(x: x - left, y: y - top)
            c.scaleBy(x: pixels, y: pixels)
            yarn.draw(in: c)
        }
        if let picture { layer.contents = picture }
    }
}

/// The ball of yarn on the desktop.
///
/// A window that covers the display and lets clicks through shows the ball, and only a layer inside it moves, just like the cat. That keeps dragging perfectly smooth.
/// A small invisible window stays on top of the ball and takes the clicks, but only while the pointer is on it.
@MainActor final class YarnWindow {
    private final class Handle: NSView {
        var onPress: () -> Void = {}
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onPress() }
    }

    private let canvas: NSPanel, handle: NSPanel
    private let ball = BallPicture()
    private var yarn: Yarn
    /// The display the ball is on, in global points with y pointing down.
    private var display: CGRect
    private var pressed = false, dragged = false
    private var start = CGPoint.zero, sincePress: Float = 0
    private var batIn: Float?
    private var handleAt: Vec2?

    private static let grip = CGFloat(Yarn.radius) + 3

    var isMoving: Bool { yarn.isMoving || batIn != nil }
    /// Whether pictures of the screen show the ball.
    var sharing = NSWindow.SharingType.readOnly { didSet { for p in [canvas, handle] { p.sharingType = sharing } } }
    var isShown = false { didSet { for p in [canvas, handle] { if isShown { p.orderFrontRegardless() } else { p.orderOut(nil) } } } }

    init(near p: CGPoint) {
        display = Self.display(at: p)
        yarn = Yarn(at: Vec2(Float(p.x + (p.x > display.midX ? -170 : 170)), Float(p.y - 40)), bounds: .zero)
        canvas = Self.panel()
        handle = Self.panel()
        canvas.ignoresMouseEvents = true
        let view = NSView()
        view.layer = CALayer()
        view.wantsLayer = true
        view.layer?.addSublayer(ball.layer)
        canvas.contentView = view
        let grip = Handle()
        grip.onPress = { [weak self] in self?.press() }
        handle.contentView = grip
        handle.setContentSize(NSSize(width: Self.grip * 2, height: Self.grip * 2))
        settle(on: display)
        step(0, pointer: p)
    }

    /// Which way a tap sends the ball: away from the cat, and never quite the same.
    static func push() -> Vec2 {
        let a = (Cat.restHeading + .random(in: -25...25)) * .pi / 180
        return Vec2(cos(a) * 480, sin(a) * 340)
    }

    private static func panel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.canHide = false
        p.isExcludedFromWindowsMenu = true
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        return p
    }

    private static func display(at p: CGPoint) -> CGRect {
        NSScreen.screens.compactMap { $0.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID }.map(CGDisplayBounds).first { $0.contains(p) } ?? CGDisplayBounds(CGMainDisplayID())
    }

    /// AppKit measures from the bottom of the main display.
    private static func appKit(_ r: CGRect) -> NSRect { NSRect(x: r.minX, y: CGDisplayBounds(CGMainDisplayID()).height - r.maxY, width: r.width, height: r.height) }

    private func settle(on display: CGRect) {
        self.display = display
        yarn.bounds = Vec4(Float(display.minX), Float(display.minY), Float(display.maxX), Float(display.maxY))
        canvas.setFrame(Self.appKit(display), display: false)
        ball.forget()
        handleAt = nil
    }

    func screensChanged() { settle(on: Self.display(at: CGPoint(x: CGFloat(yarn.position.x), y: CGFloat(yarn.position.y)))) }

    private func press() {
        pressed = true
        dragged = false
        sincePress = 0
        start = CGEvent(source: nil)?.location ?? .zero
        #if DEBUG
        start = Rehearsal.shared?.at ?? start
        #endif
        yarn.grab(at: Vec2(Float(start.x), Float(start.y)))
    }

    private var isButtonDown: Bool {
        #if DEBUG
        if Rehearsal.shared != nil { return Rehearsal.holdsButton }
        #endif
        return CGEventSource.buttonState(.combinedSessionState, button: .left)
    }

    #if DEBUG
    func rehearsePress() { press() }
    var at: Vec2 { yarn.position }
    #endif

    func step(_ dt: Float, pointer p: CGPoint) {
        sincePress += dt
        if pressed {
            if hypot(p.x - start.x, p.y - start.y) > 3 { dragged = true }
            if dragged {
                if !display.contains(p) { settle(on: Self.display(at: p)) }
                yarn.drag(to: Vec2(Float(p.x), Float(p.y)))
            }
            if !isButtonDown {
                pressed = false
                yarn.release()
                if !dragged { batIn = max(0, 0.18 - sincePress) }  // the paw lands this long after a click
            }
        }
        if let t = batIn {
            batIn = t - dt > 0 ? t - dt : nil
            if batIn == nil {
                yarn.bat(Self.push())
            }
        }
        yarn.step(dt)
        let distance = hypot(CGFloat(yarn.position.x) - p.x, CGFloat(yarn.position.y) - p.y), isOff = !pressed && distance > Self.grip
        if handle.ignoresMouseEvents != isOff { handle.ignoresMouseEvents = isOff }
        moveHandle(distance)
        draw()
    }

    private func draw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ball.draw(yarn, from: display.origin, height: display.height, pixels: canvas.backingScaleFactor)
        CATransaction.commit()
    }

    /// Moving a window is slow, so the handle follows only when the pointer comes near the ball, and never during a drag.
    private func moveHandle(_ distance: CGFloat) {
        guard !pressed, handleAt != yarn.position, distance < Self.grip + 36 else { return }
        handleAt = yarn.position
        let at = CGPoint(x: CGFloat(yarn.position.x), y: CGFloat(yarn.position.y))
        handle.setFrameOrigin(Self.appKit(CGRect(x: at.x - Self.grip, y: at.y - Self.grip, width: Self.grip * 2, height: Self.grip * 2)).origin)
    }
}
