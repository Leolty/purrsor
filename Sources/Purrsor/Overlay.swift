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
        /// Room for it in any pose, in cat units from the ground point, and the part of that which it needs now.
        var box: CGRect, part: CGRect
        var ground: CGPoint
        /// Points per cat unit now, and the largest it can get at the chosen size.
        var scale: CGFloat, largest: CGFloat
        var effect: (clip: Clip, progress: Float, opacity: Float)?
        /// How visible the cat is.
        var opacity: Float
        var pointer: CGPoint
        var laser: Laser, isLaserOnTop: Bool, laserSize: CGFloat, laserOpacity: Float
        /// The shape that takes the place of the dot, if there is one.
        var picture: SystemPointer.Picture?
    }

    let display: CGDirectDisplayID
    let bounds: CGRect
    private let pixels: CGFloat
    private let renderer: CatRenderer
    private let panel: NSPanel
    private let root = CALayer(), cat = CALayer(), effects = CALayer(), laser = CALayer(), picture = CALayer()
    private var catPages: Pages?, effectPages: (clip: Clip, pages: Pages)?
    private var drawnEffect: (clip: Clip, time: CFTimeInterval)?
    private var largest: CGFloat = 0, box = CGRect.zero, drawnLaser: (look: Laser, size: CGFloat)?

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

        for layer in [cat, effects, laser, picture] {
            layer.contentsScale = pixels
            layer.anchorPoint = .zero
            layer.isHidden = true
            root.addSublayer(layer)
        }
        panel.setFrame(screen.frame, display: false)
        #if DEBUG
        if Rehearsal.isOffstage { panel.setFrameOrigin(NSPoint(x: Rehearsal.offstage, y: screen.frame.minY)) }
        #endif
    }

    /// Whether pictures of the screen show what is in here.
    var sharing: NSWindow.SharingType { get { panel.sharingType } set { panel.sharingType = newValue } }

    /// For asking what lies above it.
    var window: CGWindowID { CGWindowID(max(0, panel.windowNumber)) }

    func open() { panel.orderFrontRegardless() }
    func close() { panel.orderOut(nil) }

    /// Puts a layer's top left corner somewhere on the display, given in points from the display's top left.
    private func place(_ layer: CALayer, at p: CGPoint) { layer.position = CGPoint(x: p.x, y: bounds.height - p.y - layer.bounds.height) }

    /// Call inside a transaction with actions disabled.
    func show(_ scene: Scene) {
        if scene.largest != largest || scene.box != box { resize(scene.largest, scene.box) }
        let g = CGPoint(x: scene.ground.x - bounds.minX, y: scene.ground.y - bounds.minY)
        let p = CGPoint(x: scene.pointer.x - bounds.minX, y: scene.pointer.y - bounds.minY)

        drawCat(scene, at: g)
        drawEffects(scene, at: g)

        // The middle of the mark is where a click lands. Whole pixels keep it sharp.
        func point(_ layer: CALayer, _ hotSpot: CGPoint) {
            place(layer, at: CGPoint(x: ((p.x - hotSpot.x) * pixels).rounded() / pixels, y: ((p.y - hotSpot.y) * pixels).rounded() / pixels))
        }
        cat.zPosition = scene.isLaserOnTop ? 0 : 1
        effects.zPosition = cat.zPosition
        laser.isHidden = scene.laserOpacity < 0.01
        if !laser.isHidden {
            if drawnLaser?.look != scene.laser || drawnLaser?.size != scene.laserSize { drawLaser(scene.laser, scene.laserSize) }
            laser.opacity = scene.laserOpacity
            point(laser, CGPoint(x: laser.bounds.width / 2, y: laser.bounds.height / 2))
        }
        let shown = scene.laser[.picture] * scene.laserOpacity
        picture.isHidden = scene.picture == nil || shown < 0.01
        if let shape = scene.picture, !picture.isHidden {
            picture.contents = shape.image
            picture.opacity = shown
            picture.bounds.size = CGSize(width: shape.size.width * scene.laserSize, height: shape.size.height * scene.laserSize)
            point(picture, CGPoint(x: shape.hotSpot.x * scene.laserSize, y: shape.hotSpot.y * scene.laserSize))
        }
    }

    /// The mark is drawn anew only while it changes its shape.
    private func drawLaser(_ look: Laser, _ size: CGFloat) {
        drawnLaser = (look, size)
        let side = 2 * Int((Laser.reach * size * pixels).rounded(.up))
        guard let c = CGContext.canvas(width: side, height: side) else { return }
        c.translateBy(x: CGFloat(side / 2), y: CGFloat(side / 2))
        c.scaleBy(x: size * pixels, y: size * pixels)
        look.draw(in: c)
        laser.contents = c.makeImage()
        laser.bounds.size = CGSize(width: CGFloat(side) / pixels, height: CGFloat(side) / pixels)
    }

    private func resize(_ scale: CGFloat, _ box: CGRect) {
        largest = scale
        self.box = box
        cat.bounds.size = CGSize(width: (box.width * scale).rounded(.up) + 2, height: (box.height * scale).rounded(.up) + 2)
        catPages = nil
        effectPages = nil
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
        let isHere = isOnScreen(box, scene.scale, at: g)
        cat.isHidden = scene.opacity < 0.01 || !isHere
        if !isHere, catPages != nil { catPages = nil; cat.contents = nil }  // displays without a cat need no memory for one
        guard !cat.isHidden else { return }
        let pages = catPages ?? Pages(width: Int(cat.bounds.width * pixels), height: Int(cat.bounds.height * pixels), device: renderer.device)
        catPages = pages
        cat.opacity = scene.opacity
        let origin = settle(cat, box: box, at: g), s = scene.scale * pixels
        // Only the part of the layer that the cat needs at its current size and length has to be worked out.
        let whole = CGRect(x: 0, y: 0, width: pages.width, height: pages.height)
        let part = CGRect(x: origin.x + scene.part.minX * s, y: origin.y + scene.part.minY * s, width: scene.part.width * s, height: scene.part.height * s).integral.intersection(whole)
        let area = MTLScissorRect(x: Int(part.minX), y: Int(part.minY), width: Int(part.width), height: Int(part.height))
        if let picture = pages.draw(.init(scene.cat, scale: Float(s), origin: Vec2(Float(origin.x), Float(origin.y)), area: area), with: renderer) { cat.contents = picture }
    }

    private func drawEffects(_ scene: Scene, at g: CGPoint) {
        guard let e = scene.effect, e.opacity * scene.opacity > 0.01, Effects.visible(in: e.clip, at: e.progress), isOnScreen(Effects.bounds(of: e.clip), scene.scale, at: g) else {
            if !effects.isHidden { effects.isHidden = true; effects.contents = nil; drawnEffect = nil }
            return
        }
        let box = Effects.bounds(of: e.clip), size = CGSize(width: (box.width * largest).rounded(.up) + 2, height: (box.height * largest).rounded(.up) + 2)
        effects.opacity = e.opacity * scene.opacity
        effects.isHidden = false
        effects.bounds.size = size
        let origin = settle(effects, box: box, at: g), s = scene.scale, now = CACurrentMediaTime()
        // The layer moves with the cat in every frame. Its contents change more slowly, so 60 new drawings a second are plenty.
        if let last = drawnEffect, last.clip == e.clip, now - last.time < 1 / 70 { return }
        let pages = effectPages?.clip == e.clip ? effectPages!.pages : Pages(width: Int(size.width * pixels), height: Int(size.height * pixels))
        effectPages = (e.clip, pages)
        drawnEffect = (e.clip, now)
        let picture = pages.draw { c in
            c.translateBy(x: origin.x, y: origin.y)
            c.scaleBy(x: s * pixels, y: s * pixels)
            Effects.draw(e.clip, at: e.progress, on: scene.cat, in: c, area: CGRect(x: -g.x / s, y: -g.y / s, width: bounds.width / s, height: bounds.height / s))
        }
        if let picture { effects.contents = picture }
    }
}
