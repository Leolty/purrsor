import AppKit
import CatKit
import simd

/// The animation in the README. The cat is the same one the app uses; only the pointer is made up.
struct Film {
    static let size = CGSize(width: 640, height: 236), framesPerSecond = 30

    /// Where the pointer goes: it leaves the last place at `from` and arrives at `to`, swinging `arc` points to the side on the way.
    private struct Move { let from: Double, to: Double, at: Vec2, arc: Float }
    private enum Cue { case click, volume, scroll, sleep }

    private static let home = Vec2(96, 196)
    private static let moves = [
        Move(from: 0.4, to: 1.2, at: Vec2(320, 168), arc: -34),
        Move(from: 1.2, to: 2.0, at: Vec2(476, 200), arc: 20),
        Move(from: 6.1, to: 6.8, at: Vec2(300, 196), arc: -26),
        Move(from: 13.4, to: 14.1, at: home, arc: 22),
    ]
    private static let cues: [(at: Double, cue: Cue)] = {
        var all: [(at: Double, cue: Cue)] = [(2.45, .click), (3.35, .volume)]
        for i in 0..<15 { all.append((4.75 + Double(i) * 0.06, .scroll)) }
        all.append((14.7, .sleep))
        return all
    }()
    /// When the pointer is shaken, how far to each side, and how often per second.
    private static let shakes: [(during: Range<Double>, reach: Float, rate: Float)] = [(7.1..<7.8, 46, 5), (10.35..<10.95, 86, 6)]
    private static let captions: [(Range<Double>, String)] = [
        (0.4..<2.2, "Move"), (2.4..<3.15, "Click"), (3.3..<4.5, "Change the volume"), (4.7..<6.0, "Scroll"), (7.1..<9.9, "Shake gently"), (10.3..<13.2, "Shake hard"), (14.7..<17.7, "Take a break"),
    ]
    private static let nudge = 17.8, length = 19.9

    /// People speed up and slow down smoothly; this is the usual model of how a hand moves.
    private static func pointer(at t: Double) -> Vec2 {
        var p = home
        for m in moves where t > m.from {
            let u = Float(min(1, (t - m.from) / (m.to - m.from))), s = u * u * u * (10 + u * (6 * u - 15)), d = m.at - p
            let side = simd_normalize(Vec2(-d.y, d.x))
            p += d * s + side * m.arc * sin(.pi * s)
        }
        for s in shakes where s.during.contains(t) { p.x += s.reach * sin(Float(t - s.during.lowerBound) * 2 * .pi * s.rate) }
        if t > nudge { p.x += 3 * Float(min(1, (t - nudge) * 8)) }
        return p
    }

    static func shoot(_ renderer: CatRenderer, to folder: URL, pixels: CGFloat = 2) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var cat = Cat(at: pointer(at: 0)), shaking = ShakeDetector(), pending = cues[...], effect: Float = 0, last = pointer(at: 0)
        let steps = 4, dt = 1 / Double(framesPerSecond * steps), w = Int(size.width * pixels), h = Int(size.height * pixels)
        for frame in 0..<Int(length * Double(framesPerSecond)) {
            let now = Double(frame) / Double(framesPerSecond)
            for step in 0..<steps {
                let t = now + Double(step) * dt, p = pointer(at: t)
                while let next = pending.first, next.at <= t {
                    pending.removeFirst()
                    switch next.cue {
                    case .click: cat.handle(.press(.left)); cat.handle(.release)
                    case .volume: cat.handle(.volume)
                    case .scroll: cat.handle(.scroll)
                    case .sleep: cat.handle(.perform(.sleep))
                    }
                }
                if p != last, let s = shaking.moved(to: p, at: t) { cat.handle(.shake(hard: s == .hard)) }
                last = p
                cat.step(Float(dt), pointer: p)
            }
            effect = Effects.visible(in: cat.clip, at: cat.progress) ? min(1, effect + 0.45) : 0
            try autoreleasepool { try save(draw(renderer, cat, pointer(at: now), now, effect, w, h, pixels), to: folder.appendingPathComponent(String(format: "%04d.png", frame))) }
        }
    }

    private static func draw(_ renderer: CatRenderer, _ cat: Cat, _ p: Vec2, _ t: Double, _ effect: Float, _ w: Int, _ h: Int, _ pixels: CGFloat) -> CGImage? {
        guard let c = CGContext.canvas(width: w, height: h), let picture = renderer.image(cat.frame, width: w, height: h, scale: cat.scale * Float(pixels), origin: cat.position * Float(pixels)) else { return nil }
        c.setFillColor(CGColor(srgbRed: 0.918, green: 0.918, blue: 0.910, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))

        if let (range, words) = captions.first(where: { $0.0.contains(t) }) {
            let alpha = min(1, (t - range.lowerBound) * 6, (range.upperBound - t) * 6)
            let text = NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 14 * pixels, weight: .medium), .foregroundColor: NSColor(white: 0.07, alpha: 0.62 * alpha)])
            let line = CTLineCreateWithAttributedString(text)
            c.saveGState()
            c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            c.textPosition = CGPoint(x: 24 * pixels, y: 34 * pixels)
            CTLineDraw(line, c)
            c.restoreGState()
        }

        c.saveGState()
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: 1, y: -1)
        c.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
        c.restoreGState()

        c.saveGState()
        c.scaleBy(x: pixels, y: pixels)
        let s = CGFloat(cat.scale), at = CGPoint(x: CGFloat(cat.position.x), y: CGFloat(cat.position.y))
        c.saveGState()
        c.translateBy(x: at.x, y: at.y)
        c.scaleBy(x: s, y: s)
        if effect > 0 {
            c.setAlpha(CGFloat(effect))
            c.beginTransparencyLayer(auxiliaryInfo: nil)
            Effects.draw(cat.clip, at: cat.progress, on: cat.frame, in: c, area: CGRect(x: -at.x / s, y: -at.y / s, width: size.width / s, height: size.height / s))
            c.endTransparencyLayer()
        }
        c.restoreGState()
        if cat.dot > 0.01 {
            c.setFillColor(CGColor(gray: 0, alpha: 0.36 * CGFloat(cat.dot)))
            c.fillEllipse(in: CGRect(x: CGFloat(p.x) - 3.75, y: CGFloat(p.y) - 3.75, width: 7.5, height: 7.5))
        }
        c.restoreGState()
        return c.makeImage()
    }
}
