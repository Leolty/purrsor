import CatKit
import CoreGraphics
import Foundation
import simd

/// The animation on top of the README: the project's name, and the cat that can't leave it alone. The cat is the same one the app uses; only the pointer is made up.
struct Banner {
    static let size = CGSize(width: 880, height: 372), framesPerSecond = 30
    private static let home = Vec2(590, 318), letterHeight: CGFloat = 118, corner = CGPoint(x: 75, y: 34)

    /// Where the pointer goes: it leaves the last place at `from` and arrives at `to`, swinging `arc` points to the side on the way.
    private struct Move { let from: Double, to: Double, at: Vec2, arc: Float }
    private enum Cue { case click(Cat.Paw), volume, scroll, sleep }

    private static let moves = [
        Move(from: 0.5, to: 1.15, at: Vec2(214, 142), arc: -40),
        Move(from: 2.0, to: 2.6, at: Vec2(536, 134), arc: 34),
        Move(from: 3.7, to: 4.4, at: Vec2(214, 300), arc: -18),
        Move(from: 6.1, to: 7.6, at: Vec2(716, 316), arc: 0),
        Move(from: 11.6, to: 12.3, at: home, arc: 16),
    ]
    private static let cues: [(at: Double, cue: Cue)] = {
        var all: [(at: Double, cue: Cue)] = [(1.4, .click(.left)), (2.85, .click(.right)), (4.7, .volume)]
        for i in 0..<24 { all.append((6.05 + Double(i) * 0.06, .scroll)) }
        all.append((12.9, .sleep))
        return all
    }()
    /// When the pointer is shaken, how far to each side, and how often per second.
    private static let shakes: [(during: Range<Double>, reach: Float, rate: Float)] = [(8.3..<8.9, 86, 6)]
    private static let captions: [(Range<Double>, String)] = [
        (0.5..<1.2, "MOVE"), (1.35..<2.0, "CLICK"), (2.75..<3.6, "RIGHT CLICK"), (4.65..<5.8, "CHANGE THE VOLUME"), (6.05..<7.6, "SCROLL"), (8.3..<11.1, "SHAKE IT"), (12.9..<16.0, "TAKE A BREAK"),
    ]
    private static let nudge = 15.9, length = 18.4

    /// One letter of the name. The cat can tip it over, or knock it off.
    private struct Letter {
        let path: CGPath, foot: CGPoint
        var tilt = Spring(), y: CGFloat = 0, speed: CGFloat = 0, falls = false, spins: Float = 0

        mutating func step(_ dt: Float) {
            if falls {
                speed += 1500 * CGFloat(dt); y += speed * CGFloat(dt); tilt.x += spins * dt
            } else {
                tilt.step(to: 0, omega: 15, zeta: 0.16, dt: dt)
                if abs(tilt.x) < 0.002, abs(tilt.v) < 0.03 { tilt.snap(to: 0) }
                guard y != 0 || speed != 0 else { return }
                speed += 1500 * CGFloat(dt); y += speed * CGFloat(dt)
                if y > 0 { y = 0; speed = abs(speed) > 60 ? -0.34 * speed : 0; tilt.v += 0.5 }
            }
        }
    }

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

    /// The card behind it, for light and for dark pages. Without one, every frame would need its own transparency, and the file would be several times as large.
    private static let cards = [("light", CGColor(srgbRed: 0.914, green: 0.914, blue: 0.906, alpha: 1)), ("dark", CGColor(srgbRed: 0.086, green: 0.106, blue: 0.133, alpha: 1))]

    static func shoot(_ renderer: CatRenderer, to folder: URL, pixels: CGFloat = 1.5) throws {
        let reels = try cards.map { try Reel(folder.appendingPathComponent($0.0), framesPerSecond: framesPerSecond) }
        var cat = Cat(at: pointer(at: 0)), shaking = ShakeDetector(), pending = cues[...], effect: Float = 0, last = pointer(at: 0), dot = Laser(), hasHit = false
        cat.size = 1.6
        cat.jump(to: last)
        var letters = Lettering.headline("PURRSOR").map { Letter(path: $0, foot: CGPoint(x: $0.boundingBox.midX, y: $0.boundingBox.maxY)) }
        let steps = 4, dt = 1 / Double(framesPerSecond * steps), w = Int(size.width * pixels), h = Int(size.height * pixels)
        for frame in 0..<Int(length * Double(framesPerSecond)) {
            let now = Double(frame) / Double(framesPerSecond)
            for step in 0..<steps {
                let t = now + Double(step) * dt, p = pointer(at: t)
                while let next = pending.first, next.at <= t {
                    pending.removeFirst()
                    switch next.cue {
                    case .click(let button): cat.handle(.press(button)); cat.handle(.release)
                    case .volume: cat.handle(.volume)
                    case .scroll: cat.handle(.scroll)
                    case .sleep: cat.handle(.perform(.sleep))
                    }
                }
                if p != last, let s = shaking.moved(to: p, at: t) { cat.handle(.shake(hard: s == .hard)) }
                last = p
                cat.step(Float(dt), pointer: p)

                // The first swat tips a letter over, the second one knocks it off. A meow makes them all jump, and brings back the one that fell.
                let hits = [.left, .right].contains(cat.clip) && Effects.visible(in: cat.clip, at: cat.progress)
                if hits, !hasHit {
                    let i = t < 2 ? 1 : 4
                    if i == 1 { letters[i].tilt.v = -4.2 } else { letters[i].falls = true; letters[i].speed = -260; letters[i].spins = 2.4 }
                }
                hasHit = hits
                for i in letters.indices {
                    if abs(t - 4.82 - Double(i) * 0.055) < dt / 2 {
                        if letters[i].falls { letters[i] = Letter(path: letters[i].path, foot: letters[i].foot, y: -260) } else { letters[i].speed = -240 }
                    }
                    letters[i].step(Float(dt))
                }
            }
            effect = Effects.visible(in: cat.clip, at: cat.progress) ? min(1, effect + 0.45) : 0
            let isOnLetter = letters.contains { !$0.falls && $0.path.boundingBox.insetBy(dx: -0.1, dy: -0.1).contains(CGPoint(x: (CGFloat(last.x) - corner.x) / letterHeight, y: (CGFloat(last.y) - corner.y) / letterHeight)) }
            dot.step(1 / Float(framesPerSecond), towards: isOnLetter ? .target : .dot)
            try autoreleasepool {
                guard let picture = renderer.image(cat.frame, width: w, height: h, scale: cat.scale * Float(pixels), origin: cat.position * Float(pixels)) else { return }
                for (card, reel) in zip(cards, reels) {
                    guard let c = CGContext.canvas(width: w, height: h) else { return }
                    c.scaleBy(x: pixels, y: pixels)
                    c.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: 22, cornerHeight: 22, transform: nil))
                    c.clip()
                    c.setFillColor(card.1)
                    c.fill(CGRect(origin: .zero, size: size))
                    draw(letters, in: c)
                    caption(at: now, in: c)
                    c.drawUpright(picture, in: CGRect(origin: .zero, size: size))
                    if effect > 0 { draw(cat, effect, in: c) }
                    c.translateBy(x: CGFloat(last.x), y: CGFloat(last.y))
                    c.scaleBy(x: 1.5, y: 1.5)
                    dot.draw(in: c)
                    try reel.add(c.makeImage())
                }
            }
        }
        for reel in reels { try reel.finish() }
    }

    /// The marks around the cat, such as its speech bubble.
    private static func draw(_ cat: Cat, _ strength: Float, in c: CGContext) {
        let s = CGFloat(cat.scale), at = CGPoint(x: CGFloat(cat.position.x), y: CGFloat(cat.position.y))
        c.saveGState()
        c.translateBy(x: at.x, y: at.y)
        c.scaleBy(x: s, y: s)
        c.setAlpha(CGFloat(strength))
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        Effects.draw(cat.clip, at: cat.progress, on: cat.frame, in: c, area: CGRect(x: -at.x / s, y: -at.y / s, width: size.width / s, height: size.height / s))
        c.endTransparencyLayer()
        c.restoreGState()
    }

    /// Like the cat, the name is black with a pale outline, so that it can be read on a light and on a dark card.
    private static func draw(_ letters: [Letter], in c: CGContext) {
        c.saveGState()
        c.translateBy(x: corner.x, y: corner.y)
        c.scaleBy(x: letterHeight, y: letterHeight)
        for group in [letters.filter { !$0.falls }, letters.filter(\.falls)] {
            for (width, color) in [(0.345, Gallery.paper), (0.235, Gallery.ink)] as [(CGFloat, CGColor)] {
                for l in group {
                    c.saveGState()
                    c.translateBy(x: l.foot.x, y: l.foot.y + l.y / letterHeight)
                    c.rotate(by: CGFloat(l.tilt.x))
                    c.translateBy(x: -l.foot.x, y: -l.foot.y)
                    Gallery.stroke(l.path, width, color, in: c)
                    c.restoreGState()
                }
            }
        }
        c.restoreGState()
    }

    private static func caption(at t: Double, in c: CGContext) {
        guard let (range, words) = captions.first(where: { $0.0.contains(t) }) else { return }
        let alpha = min(1, (t - range.lowerBound) * 7, (range.upperBound - t) * 7)
        Gallery.write(words, height: 17, weight: 0.17, middle: CGPoint(x: size.width / 2, y: size.height - 17), color: CGColor(srgbRed: 0.54, green: 0.54, blue: 0.53, alpha: alpha), in: c)
    }
}
