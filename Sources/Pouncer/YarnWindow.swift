import AppKit
import CatKit

/// A small window that carries the ball of yarn across the desktop. It takes clicks only while the pointer is on the ball.
@MainActor final class YarnWindow {
    private final class View: NSView {
        var onPress: () -> Void = {}
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onPress() }
    }

    private let panel: NSPanel
    private let ball = CALayer()
    private var yarn: Yarn
    private var pressed = false, dragged = false
    private var start = CGPoint.zero, sincePress: Float = 0
    private var batIn: Float?
    private var drawnFor: Vec2?
    private var pages: Pages?

    var isMoving: Bool { yarn.isMoving || batIn != nil }
    var isShown = false { didSet { if isShown { panel.orderFrontRegardless() } else { panel.orderOut(nil) } } }

    init(near p: CGPoint) {
        let area = YarnWindow.area(around: p)
        let x = Float(p.x) + (Float(p.x) > (area.x + area.z) / 2 ? -170 : 170)
        yarn = Yarn(at: Vec2(x, Float(p.y) - 40), bounds: area)
        let side = CGFloat(Yarn.reach) * 2 + 2
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: side, height: side), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        let view = View(frame: NSRect(x: 0, y: 0, width: side, height: side))
        view.layer = CALayer()
        view.wantsLayer = true
        panel.contentView = view
        ball.anchorPoint = .zero
        ball.bounds = CGRect(x: 0, y: 0, width: side - 2, height: side - 2)
        view.layer?.addSublayer(ball)
        view.onPress = { [weak self] in self?.press() }
        step(0, pointer: p)
    }

    /// The display a point is on, in global coordinates with y pointing down.
    private static func area(around p: CGPoint) -> Vec4 {
        let r = NSScreen.screens.compactMap { $0.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID }.map(CGDisplayBounds).first { $0.contains(p) } ?? CGDisplayBounds(CGMainDisplayID())
        return Vec4(Float(r.minX), Float(r.minY), Float(r.maxX), Float(r.maxY))
    }

    func screensChanged() { yarn.bounds = YarnWindow.area(around: CGPoint(x: CGFloat(yarn.position.x), y: CGFloat(yarn.position.y))) }

    private func press() {
        pressed = true
        dragged = false
        sincePress = 0
        start = CGEvent(source: nil)?.location ?? .zero
        yarn.grab(at: Vec2(Float(start.x), Float(start.y)))
    }

    func step(_ dt: Float, pointer p: CGPoint) {
        let at = Vec2(Float(p.x), Float(p.y))
        sincePress += dt
        if pressed {
            if hypot(p.x - start.x, p.y - start.y) > 3 { dragged = true }
            if dragged {
                yarn.bounds = YarnWindow.area(around: p)
                yarn.drag(to: at)
            }
            if !CGEventSource.buttonState(.combinedSessionState, button: .left) {
                pressed = false
                yarn.release()
                if !dragged { batIn = max(0, 0.18 - sincePress) }  // the paw lands this long after a click
            }
        }
        if let t = batIn {
            batIn = t - dt > 0 ? t - dt : nil
            if batIn == nil {
                let a = (Cat.restHeading + .random(in: -25...25)) * .pi / 180
                yarn.bat(Vec2(cos(a) * 480, sin(a) * 340))
            }
        }
        yarn.step(dt)
        panel.ignoresMouseEvents = !pressed && hypot(CGFloat(yarn.position.x) - p.x, CGFloat(yarn.position.y) - p.y) > CGFloat(Yarn.radius) + 3
        draw()
    }

    private func draw() {
        guard drawnFor != yarn.position || yarn.isMoving else { return }
        drawnFor = yarn.position
        let side = panel.frame.width, top = CGDisplayBounds(CGMainDisplayID()).height  // AppKit measures from the bottom of the main display
        let x = CGFloat(yarn.position.x) - side / 2, y = CGFloat(yarn.position.y) - side / 2
        let scale = panel.screen?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.setFrameOrigin(NSPoint(x: x.rounded(.down), y: top - y.rounded(.down) - side))
        // Windows sit on whole points. The layer makes up the difference, so that a slowly rolling ball does not judder.
        ball.contentsScale = scale
        ball.position = CGPoint(x: x - x.rounded(.down), y: 2 - (y - y.rounded(.down)))
        let size = Int(ball.bounds.width * scale)
        if pages?.width != size { pages = Pages(width: size, height: size) }
        ball.contents = pages?.draw { c in
            c.scaleBy(x: scale, y: scale)
            c.translateBy(x: CGFloat(Yarn.reach), y: CGFloat(Yarn.reach))
            yarn.draw(in: c)
        }
        CATransaction.commit()
    }
}
