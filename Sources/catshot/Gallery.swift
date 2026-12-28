import CatKit
import CoreGraphics
import Foundation
import simd

/// The other pictures in the README and on the project page. All but the card are transparent, for light and dark pages.
enum Gallery {
    static let ink = CGColor(srgbRed: 0.043, green: 0.043, blue: 0.043, alpha: 1), paper = CGColor(srgbRed: 0.965, green: 0.965, blue: 0.957, alpha: 1)

    static func stroke(_ path: CGPath, _ width: CGFloat, _ color: CGColor, in c: CGContext) {
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.setLineWidth(width)
        c.setStrokeColor(color)
        c.addPath(path)
        c.strokePath()
    }

    /// Writes a line in the cat's lettering. `weight` is the width of the brush, compared with the height of the letters.
    static func write(_ words: String, height: CGFloat, weight: CGFloat, middle: CGPoint, color: CGColor, outline: CGFloat = 0, in c: CGContext) {
        let line = CGMutablePath()
        for letter in Lettering.headline(words) { line.addPath(letter) }
        let box = line.boundingBox
        c.saveGState()
        c.translateBy(x: middle.x, y: middle.y)
        c.scaleBy(x: height, y: height)
        c.translateBy(x: -box.midX, y: -0.5)
        if outline > 0 { stroke(line, weight + 2 * outline, paper, in: c) }
        stroke(line, weight, color, in: c)
        c.restoreGState()
    }

    // MARK: Tricks

    private static let tricks: [(name: String, clip: Clip)] = [
        ("move", .walk), ("left", .left), ("right", .right), ("both", .both), ("drag", .stretch), ("load", .loading),
        ("scroll", .roll), ("volume", .meow), ("pet", .purr), ("circle", .spin), ("rest", .sleep), ("wake", .wake),
    ]

    /// Writes the frames of one animation per trick, each into a folder of its own.
    static func shootTricks(_ renderer: CatRenderer, to folder: URL, pixels: Float = 1.5) throws {
        for trick in tricks where trick.name != "drag" {
            let reel = try Reel(folder.appendingPathComponent(trick.name)), length = trick.clip.duration
            // Whatever ends takes a short break before it starts again. Short animations repeat, so that the pause doesn't come too often.
            let rounds = trick.clip.loops ? 1 : max(1, Int(1.2 / length)), rest: Float = trick.clip.loops ? 0 : 1
            let frames = Int(((length * Float(rounds) + rest) * 30).rounded())
            for i in 0..<frames {
                let t = Float(i) / 30, u = trick.clip.loops ? Float(i) / Float(frames) : t < length * Float(rounds) ? (t / length).truncatingRemainder(dividingBy: 1) : 1
                try autoreleasepool { try reel.add(tile(renderer, trick.clip, u, pixels)) }
            }
            try reel.finish()
        }
    }

    /// The cat holds on to a ball of yarn that is pulled along, first gently and then faster, seen by someone who goes along.
    static func shootDrag(_ renderer: CatRenderer, to folder: URL, pixels: Float = 1.5) throws {
        let reel = try Reel(folder), frames = 72, dt: Float = 1 / 30, w = Int(156 * pixels), h = Int(146 * pixels), scale = 31 * pixels
        let heading: Float = 158, way = Vec2(cos(radians(heading)), sin(radians(heading))), hand = Vec2(48, 104)
        var yarn = Yarn(at: .zero, bounds: Vec4(-1e6, -1e6, 1e6, 1e6)), p = Vec2.zero
        yarn.grab(at: p)
        for i in -frames..<frames {
            let t = fract(Float(i + frames) / Float(frames)), pull = 0.42 + 0.40 * sin(2 * .pi * t)
            for _ in 0..<4 { p += way * (120 + 420 * pull) * dt / 4; yarn.drag(to: p); yarn.step(dt / 4) }
            guard i >= 0 else { continue }
            let pose = Pet.black.hold(at: t, pull: pull, up: 0, steps: (fract(t * 7), 0.8 * (1 - 0.6 * pull)))
            let paws = Camera.basis(heading: heading) * Pet.black.grip(pose), arm = Vec2(paws.x, -paws.y), feet = hand - arm * 31 - simd_normalize(arm) * Float(Laser().width(picture: 0))  // they hold it by its edge
            guard let c = CGContext.canvas(width: w, height: h), let cat = renderer.image(CatFrame(pose: pose, heading: heading, pet: .black), width: w, height: h, scale: scale, origin: feet * pixels) else { return }
            c.saveGState()
            c.scaleBy(x: CGFloat(pixels), y: CGFloat(pixels))
            c.translateBy(x: CGFloat(hand.x), y: CGFloat(hand.y))
            c.scaleBy(x: 0.77, y: 0.77)
            yarn.draw(in: c)
            c.restoreGState()
            c.drawUpright(cat, in: CGRect(x: 0, y: 0, width: w, height: h))
            c.scaleBy(x: CGFloat(pixels), y: CGFloat(pixels))
            c.translateBy(x: CGFloat(hand.x), y: CGFloat(hand.y))
            Laser().draw(in: c)
            try reel.add(c.makeImage())
        }
        try reel.finish()
    }

    private static func tile(_ renderer: CatRenderer, _ clip: Clip, _ u: Float, _ pixels: Float) -> CGImage? {
        renderer.portrait(clip, at: u, width: Int(156 * pixels), height: Int(146 * pixels), scale: 31 * pixels, origin: Vec2(78, 124) * pixels)
    }

    // MARK: Looks

    /// The black cat, changed with nothing but the sliders and colors of the Look page.
    private static let looks: [(clip: Clip, u: Float, pet: Pet)] = {
        func cat(_ change: (inout Taste) -> Void) -> Pet { var t = Taste(); change(&t); return Pet.black.with(t) }
        func rgb(_ hex: Int) -> Vec3 { Vec3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) / 255 }
        return [
            (.idle, 0, cat { $0.fur = rgb(0x7C828A); $0.pattern = .tabby; $0.eyes = rgb(0x63B85C) }),
            (.sit, 0, cat { $0.fur = rgb(0xF5F2EC); $0.eyes = rgb(0x59B7FF); $0.border = rgb(0x3D8BFF); $0.eyeSize = 1.3 }),
            (.walk, 0.62, cat { $0.pattern = .socks; $0.eyes = rgb(0x63B85C); $0.border = rgb(0xE5B43A); $0.ears = 1.3 }),
            (.purr, 0.02, cat { $0.fur = rgb(0xF0DFC4); $0.pattern = .socks; $0.marks = rgb(0x4A3A32); $0.eyes = rgb(0x59B7FF); $0.border = rgb(0x4A3A32) }),
            (.stretch, 0.42, cat { $0.fur = rgb(0x6B4A34); $0.pattern = .tabby; $0.body = 1.2; $0.tail = 0.6; $0.ears = 0.75 }),
            (.sleep, 0.45, cat { $0.fur = rgb(0xEB8C33); $0.pattern = .tabby }),
        ]
    }()

    static func drawLooks(_ renderer: CatRenderer, pixels: CGFloat = 2) -> CGImage? {
        let cell = CGSize(width: 140, height: 146)
        guard let c = CGContext.canvas(width: Int(cell.width * CGFloat(looks.count) * pixels), height: Int(cell.height * pixels)) else { return nil }
        c.scaleBy(x: pixels, y: pixels)
        for (i, look) in looks.enumerated() {
            let frame = CatFrame(look.pet, look.clip, at: look.u, heading: 135)
            guard let cat = renderer.image(frame, width: Int(cell.width * pixels), height: Int(cell.height * pixels), scale: Float(34 * pixels), origin: Vec2(66, 122) * Float(pixels)) else { return nil }
            c.drawUpright(cat, in: CGRect(origin: CGPoint(x: CGFloat(i) * cell.width, y: 0), size: cell))
        }
        return c.makeImage()
    }

    // MARK: Marks

    /// The shapes of the pointer, enlarged.
    static func drawMarks(to folder: URL, side: Int = 176) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, shape) in [("dot", .dot), ("target", .target), ("beam", .beam), ("arrow", .picture)] as [(String, Laser.Shape)] {
            guard let c = CGContext.canvas(width: side, height: side) else { return }
            c.translateBy(x: CGFloat(side) / 2, y: CGFloat(side) / 2)
            c.scaleBy(x: CGFloat(side) / 24, y: CGFloat(side) / 24)
            if shape == .picture {
                let arrow = CGMutablePath()
                arrow.addLines(between: [(-9, 0), (-4.7, -4.4), (-4.7, -1.1), (4.7, -1.1), (4.7, -4.4), (9, 0), (4.7, 4.4), (4.7, 1.1), (-4.7, 1.1), (-4.7, 4.4)].map { CGPoint(x: $0.0, y: $0.1) })
                arrow.closeSubpath()
                stroke(arrow, 2.7, paper, in: c)
                c.setFillColor(ink)
                c.addPath(arrow)
                c.fillPath()
            } else {
                var mark = Laser()
                mark.jump(to: shape)
                mark.draw(in: c)
            }
            try save(c.makeImage(), to: folder.appendingPathComponent("\(name).png"))
        }
    }

    // MARK: Button and card

    /// The main button is black. The other one is only outlined, so that it's clear which is which.
    static func drawButton(_ words: String, isMain: Bool, pixels: CGFloat = 2) -> CGImage? {
        let size = CGSize(width: 292, height: 72)
        guard let c = CGContext.canvas(width: Int(size.width * pixels), height: Int(size.height * pixels)) else { return nil }
        c.scaleBy(x: pixels, y: pixels)
        for (inset, color) in (isMain ? [(4, paper), (8, ink)] : [(4, paper), (8, ink), (10.5, paper)]) as [(CGFloat, CGColor)] {
            let r = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
            c.setFillColor(color)
            c.addPath(CGPath(roundedRect: r, cornerWidth: r.height / 2, cornerHeight: r.height / 2, transform: nil))
            c.fillPath()
        }
        write(words, height: 17, weight: 0.17, middle: CGPoint(x: size.width / 2, y: size.height / 2), color: isMain ? paper : ink, in: c)
        return c.makeImage()
    }

    /// What chats and social networks show next to a link to the project page.
    static func drawCard(_ renderer: CatRenderer) -> CGImage? {
        let w = 1200, h = 630, place = Vec2(828, 520), scale: Float = 112
        guard let c = CGContext.canvas(width: w, height: h), let cat = renderer.image(CatFrame(.black, .walk, at: 0.62), width: w, height: h, scale: scale, origin: place) else { return nil }
        c.setFillColor(CGColor(srgbRed: 0.914, green: 0.914, blue: 0.906, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        write("PURRSOR", height: 152, weight: 0.235, middle: CGPoint(x: 600, y: 178), color: ink, in: c)
        write("CAT GOT YOUR CURSOR", height: 34, weight: 0.17, middle: CGPoint(x: 405, y: 470), color: ink, in: c)
        c.drawUpright(cat, in: CGRect(x: 0, y: 0, width: w, height: h))
        c.translateBy(x: 690, y: 528)
        c.scaleBy(x: 2.8, y: 2.8)
        Laser().draw(in: c)
        return c.makeImage()
    }
}
