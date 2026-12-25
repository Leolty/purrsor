import AppKit
import CatKit
import Metal
import QuartzCore

/// A transparent window that covers one display, lets every click through, and shows the cat wherever it is on that display.
///
/// The window never moves. Only small layers inside it do, in the same transaction as the drawing they show, so picture and position are always from the same frame.
@MainActor final class Overlay {
    /// Everything the overlays need to show one frame. Positions are global, in points, with y pointing down.
    struct Scene {
        var cat: CatFrame
        var ground: CGPoint
        /// Points per cat unit now, and the largest it can get at the chosen size.
        var scale: CGFloat, largest: CGFloat
        var effect: (clip: Clip, progress: Float, opacity: Float)?
        var pointer: CGPoint
        /// How visible the red dot is, and its size, where 1 is normal.
        var dot: Float, dotSize: CGFloat
        var glyph: SystemPointer.Glyph?
        var opacity: Float
    }

    let display: CGDirectDisplayID
    let bounds: CGRect
    private let pixels: CGFloat
    private let renderer: CatRenderer
    private let panel: NSPanel
    private let root = CALayer(), cat = CALayer(), effects = CALayer(), dot = CALayer(), glyph = CALayer()
    private var catPages: Pages?, effectPages: [Clip: Pages] = [:]
    private var drawnEffect: (clip: Clip, time: CFTimeInterval)?
    private var largest: CGFloat = 0, drawnDot: CGFloat = 0

    init(screen: NSScreen, display: CGDirectDisplayID, renderer: CatRenderer) {
        self.display = display
        self.renderer = renderer
        bounds = CGDisplayBounds(display)
        pixels = screen.backingScaleFactor

        panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.isExcludedFromWindowsMenu = true
        panel.setAccessibilityElement(false)

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.layer = root
        view.wantsLayer = true
        panel.contentView = view

        for layer in [cat, effects, dot, glyph] {
            layer.contentsScale = pixels
            layer.anchorPoint = .zero
            layer.isHidden = true
            root.addSublayer(layer)
        }
        root.opacity = 0
        panel.setFrame(screen.frame, display: false)
    }

    func open() { panel.orderFrontRegardless() }
    func close() { panel.orderOut(nil) }

    /// Puts a layer's top left corner somewhere on the display, given in points from the display's top left.
    private func place(_ layer: CALayer, at p: CGPoint) { layer.position = CGPoint(x: p.x, y: bounds.height - p.y - layer.bounds.height) }

    /// Call inside a transaction with actions disabled.
    func show(_ scene: Scene) {
        root.opacity = scene.opacity
        guard scene.opacity > 0.004 else { return }
        if scene.largest != largest { resize(scene.largest) }
        let g = CGPoint(x: scene.ground.x - bounds.minX, y: scene.ground.y - bounds.minY)
        let p = CGPoint(x: scene.pointer.x - bounds.minX, y: scene.pointer.y - bounds.minY)

        drawCat(scene, at: g)
        drawEffects(scene, at: g)

        dot.isHidden = scene.dot < 0.01 || scene.glyph != nil
        if !dot.isHidden {
            if dot.contents == nil || drawnDot != scene.dotSize { drawDot(scene.dotSize) }
            dot.opacity = scene.dot
            // Its middle is where a click lands. Whole pixels keep it sharp.
            let half = dot.bounds.width / 2
            place(dot, at: CGPoint(x: ((p.x - half) * pixels).rounded() / pixels, y: ((p.y - half) * pixels).rounded() / pixels))
        }
        glyph.isHidden = scene.glyph == nil
        if let shape = scene.glyph {
            glyph.contents = shape.image
            glyph.bounds.size = shape.size
            place(glyph, at: CGPoint(x: ((p.x - shape.hotSpot.x) * pixels).rounded() / pixels, y: ((p.y - shape.hotSpot.y) * pixels).rounded() / pixels))
        }
    }

    /// The dot always looks the same, so it is drawn only once for every size.
    private func drawDot(_ size: CGFloat) {
        drawnDot = size
        let side = 2 * Int((Laser.reach * size * pixels).rounded(.up))
        guard let c = CGContext.canvas(width: side, height: side) else { return }
        c.translateBy(x: CGFloat(side / 2), y: CGFloat(side / 2))
        c.scaleBy(x: size * pixels, y: size * pixels)
        Laser.draw(in: c)
        dot.contents = c.makeImage()
        dot.bounds.size = CGSize(width: CGFloat(side) / pixels, height: CGFloat(side) / pixels)
    }

    private func resize(_ scale: CGFloat) {
        largest = scale
        cat.bounds.size = CGSize(width: (CatFrame.box.width * scale).rounded(.up) + 2, height: (CatFrame.box.height * scale).rounded(.up) + 2)
        catPages = Pages(width: Int(cat.bounds.width * pixels), height: Int(cat.bounds.height * pixels), device: renderer.device)
        effectPages = [:]
        drawnEffect = nil
    }

    /// Where a layer goes so that a point inside it lands on `g`. Layers sit on whole pixels; the rest is returned, to be drawn instead, so that slow movement stays smooth and sharp.
    private func settle(_ layer: CALayer, box: CGRect, at g: CGPoint) -> CGPoint {
        let left = ((g.x + box.minX * largest) * pixels).rounded(.down), top = ((g.y + box.minY * largest) * pixels).rounded(.down)
        place(layer, at: CGPoint(x: left / pixels, y: top / pixels))
        return CGPoint(x: g.x * pixels - left, y: g.y * pixels - top)
    }

    private func isOnScreen(_ box: CGRect, _ scale: CGFloat, at g: CGPoint) -> Bool {
        CGRect(x: g.x + box.minX * scale, y: g.y + box.minY * scale, width: box.width * scale, height: box.height * scale).intersects(CGRect(origin: .zero, size: bounds.size))
    }

    private func drawCat(_ scene: Scene, at g: CGPoint) {
        cat.isHidden = !isOnScreen(CatFrame.box, scene.scale, at: g)
        guard !cat.isHidden, let pages = catPages else { return }
        let origin = settle(cat, box: CatFrame.box, at: g), s = scene.scale * pixels
        // Only the part of the layer that the cat needs at its current size has to be worked out.
        let whole = CGRect(x: 0, y: 0, width: pages.width, height: pages.height)
        let part = CGRect(x: origin.x + CatFrame.box.minX * s, y: origin.y + CatFrame.box.minY * s, width: CatFrame.box.width * s, height: CatFrame.box.height * s).integral.intersection(whole)
        let area = MTLScissorRect(x: Int(part.minX), y: Int(part.minY), width: Int(part.width), height: Int(part.height))
        if let picture = pages.draw(.init(scene.cat, scale: Float(s), origin: Vec2(Float(origin.x), Float(origin.y)), area: area), with: renderer) { cat.contents = picture }
    }

    private func drawEffects(_ scene: Scene, at g: CGPoint) {
        guard let e = scene.effect, e.opacity > 0.01, Effects.visible(in: e.clip, at: e.progress), isOnScreen(Effects.bounds(of: e.clip), scene.scale, at: g) else {
            if !effects.isHidden { effects.isHidden = true; effects.contents = nil; drawnEffect = nil }
            return
        }
        let box = Effects.bounds(of: e.clip), size = CGSize(width: (box.width * largest).rounded(.up) + 2, height: (box.height * largest).rounded(.up) + 2)
        effects.opacity = e.opacity
        effects.isHidden = false
        effects.bounds.size = size
        let origin = settle(effects, box: box, at: g), s = scene.scale, now = CACurrentMediaTime()
        // The layer moves with the cat in every frame. Its contents change more slowly, so 60 new drawings a second are plenty.
        if let last = drawnEffect, last.clip == e.clip, now - last.time < 1 / 70 { return }
        if effectPages[e.clip] == nil { effectPages[e.clip] = Pages(width: Int(size.width * pixels), height: Int(size.height * pixels)) }
        drawnEffect = (e.clip, now)
        let picture = effectPages[e.clip]?.draw { c in
            c.translateBy(x: origin.x, y: origin.y)
            c.scaleBy(x: s * pixels, y: s * pixels)
            Effects.draw(e.clip, at: e.progress, on: scene.cat, in: c, area: CGRect(x: -g.x / s, y: -g.y / s, width: bounds.width / s, height: bounds.height / s))
        }
        if let picture { effects.contents = picture }
    }
}
