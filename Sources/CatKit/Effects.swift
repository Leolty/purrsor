import CoreGraphics
import Foundation

/// The hand-drawn marks around the cat: speech bubble, hearts, Zzz, scratch lines, stars and wobble lines.
///
/// Everything is drawn in cat units with y pointing down and the origin at the cat's ground point, so the caller only has to set up the context.
public enum Effects {
    /// The box that one animation's marks stay inside, whichever way the cat faces.
    public static func bounds(of clip: Clip) -> CGRect {
        switch clip {
        case .sleep, .wake: CGRect(x: -0.7, y: -2.4, width: 2.6, height: 2.0)
        case .left, .right, .both: CGRect(x: -2.1, y: -0.9, width: 4.2, height: 2.0)
        case .spin: CGRect(x: -2.1, y: -2.8, width: 4.2, height: 2.6)
        case .purr: CGRect(x: -2.0, y: -3.1, width: 4.0, height: 2.7)
        default: CGRect(x: -3.0, y: -4.1, width: 6.0, height: 4.1)
        }
    }

    static let paper = CGColor(srgbRed: 0.965, green: 0.965, blue: 0.949, alpha: 1)
    static let ink = CGColor(srgbRed: 0.043, green: 0.043, blue: 0.043, alpha: 1)
    static let amber = CGColor(srgbRed: 0.902, green: 0.714, blue: 0.235, alpha: 1)
    static let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

    /// Whether there is anything to draw, so that the caller can skip the work.
    public static func visible(in clip: Clip, at u: Float) -> Bool {
        switch clip {
        case .meow, .purr, .sleep: true
        case .wake: u < 0.10
        case .left, .right, .both: strike(u) != nil
        case .spin: u > 0.56 && u < 0.97
        default: false
        }
    }

    /// - Parameter area: the part of the screen that can be seen, in the same coordinates. The speech bubble moves to stay inside it.
    public static func draw(_ clip: Clip, at u: Float, on cat: CatFrame, in c: CGContext, area: CGRect = .infinite, still: Bool = false) {
        guard visible(in: clip, at: u) else { return }
        let at = cat.landmarks
        c.setLineCap(.round)
        c.setLineJoin(.round)
        switch clip {
        case .meow: bubble(cat.pet.word, u, at, c, area)
        case .purr:
            wobble(u, at, c)
            if !still { hearts(u, at, c) }
        case .sleep: zzz(u, 1, at, c)
        case .wake: zzz(0.3, saturate((0.10 - u) / 0.05), at, c)
        case .left: scratch(u, at.frontLeft, cat.heading, c)
        case .right: scratch(u, at.frontRight, cat.heading, c)
        case .both: scratch(u, (at.frontLeft + at.frontRight) / 2, cat.heading, c)
        case .spin: stars(u, at, c)
        default: break
        }
    }

    // MARK: Meow

    private static let letters: [Character: (advance: CGFloat, strokes: [[(CGFloat, CGFloat)]])] = [
        "A": (0.98, [[(0, 1), (0.38, 0), (0.78, 1)], [(0.14, 0.66), (0.64, 0.62)]]),
        "B": (0.86, [[(0.08, 0.02), (0.06, 0.98)], [(0.04, 0.04), (0.46, 0.06), (0.58, 0.24), (0.42, 0.44), (0.1, 0.48), (0.52, 0.54), (0.64, 0.74), (0.48, 0.95), (0.04, 0.97)]]),
        "C": (0.92, [[(0.72, 0.16), (0.46, 0.02), (0.16, 0.18), (0.04, 0.54), (0.2, 0.9), (0.5, 0.98), (0.74, 0.82)]]),
        "D": (0.94, [[(0.08, 0.03), (0.06, 0.97)], [(0.02, 0.04), (0.42, 0.06), (0.7, 0.3), (0.72, 0.62), (0.5, 0.9), (0.04, 0.97)]]),
        "E": (0.86, [[(0.62, 0.03), (0.06, 0.08), (0.1, 0.95), (0.68, 0.9)], [(0.08, 0.5), (0.56, 0.46)]]),
        "F": (0.8, [[(0.62, 0.03), (0.06, 0.07), (0.08, 1)], [(0.07, 0.5), (0.52, 0.46)]]),
        "G": (0.96, [[(0.72, 0.16), (0.44, 0.02), (0.14, 0.2), (0.04, 0.56), (0.2, 0.9), (0.52, 0.98), (0.74, 0.8), (0.74, 0.56), (0.44, 0.56)]]),
        "H": (0.94, [[(0.06, 0), (0.08, 1)], [(0.7, 0), (0.68, 1)], [(0.08, 0.5), (0.68, 0.47)]]),
        "I": (0.34, [[(0.1, 0.02), (0.08, 0.98)]]),
        "J": (0.74, [[(0.5, 0.02), (0.52, 0.7), (0.36, 0.96), (0.12, 0.92), (0.02, 0.72)]]),
        "K": (0.88, [[(0.08, 0), (0.06, 1)], [(0.64, 0.02), (0.1, 0.54), (0.68, 0.98)]]),
        "L": (0.78, [[(0.1, 0), (0.06, 0.94), (0.62, 0.92)]]),
        "M": (1.12, [[(0, 1), (0.12, 0.02), (0.42, 0.62), (0.74, 0), (0.9, 1)]]),
        "N": (0.94, [[(0.04, 1), (0.08, 0.02), (0.66, 0.96), (0.7, 0)]]),
        "O": (1.02, [[(0.42, 0.02), (0.12, 0.2), (0.03, 0.55), (0.2, 0.92), (0.5, 0.98), (0.78, 0.75), (0.82, 0.35), (0.62, 0.06), (0.42, 0.02)]]),
        "P": (0.82, [[(0.1, 1), (0.08, 0.04), (0.48, 0.04), (0.64, 0.26), (0.5, 0.5), (0.1, 0.54)]]),
        "Q": (1.04, [[(0.42, 0.02), (0.12, 0.2), (0.03, 0.55), (0.2, 0.92), (0.5, 0.98), (0.78, 0.75), (0.82, 0.35), (0.62, 0.06), (0.42, 0.02)], [(0.54, 0.7), (0.88, 1.06)]]),
        "R": (0.88, [[(0.1, 1), (0.08, 0.04), (0.48, 0.04), (0.64, 0.26), (0.5, 0.48), (0.1, 0.54)], [(0.36, 0.53), (0.68, 0.99)]]),
        "S": (0.8, [[(0.6, 0.14), (0.36, 0.01), (0.1, 0.16), (0.16, 0.4), (0.5, 0.56), (0.62, 0.78), (0.4, 0.98), (0.04, 0.88)]]),
        "T": (0.88, [[(0, 0.05), (0.74, 0.02)], [(0.38, 0.04), (0.36, 1)]]),
        "U": (0.92, [[(0.06, 0), (0.08, 0.66), (0.26, 0.96), (0.5, 0.94), (0.68, 0.66), (0.7, 0)]]),
        "V": (0.9, [[(0.02, 0), (0.38, 0.98), (0.74, 0)]]),
        "W": (1.2, [[(0, 0.04), (0.22, 0.96), (0.5, 0.36), (0.76, 0.95), (1.02, 0)]]),
        "X": (0.86, [[(0.04, 0.02), (0.68, 0.98)], [(0.68, 0), (0.02, 1)]]),
        "Y": (0.86, [[(0.02, 0), (0.36, 0.48)], [(0.72, 0), (0.3, 1)]]),
        "Z": (0.86, [[(0.04, 0.06), (0.66, 0.03), (0.04, 0.95), (0.7, 0.94)]]),
        "!": (0.3, [[(0.2, -0.08), (0.1, 0.62)], [(0.05, 0.93), (0.06, 0.95)]]),
        "?": (0.7, [[(0.06, 0.2), (0.26, 0.01), (0.54, 0.1), (0.54, 0.34), (0.28, 0.5), (0.26, 0.66)], [(0.24, 0.93), (0.25, 0.95)]]),
        " ": (0.45, []),
    ]
    /// The letters for the project page.
    static var web: String {
        let rows = letters.sorted { $0.key < $1.key }.map { key, glyph -> String in
            let strokes = glyph.strokes.map { "[" + $0.map { Web.list([Float($0.0), Float($0.1)]) }.joined(separator: ",") + "]" }
            return "\"\(key)\": [\(Web.number(Float(glyph.advance))), [\(strokes.joined(separator: ","))]]"
        }
        return "{ \(rows.joined(separator: ", ")) }"
    }
    /// Whether every letter of a word can be written.
    static func canWrite(_ word: String) -> Bool { word.allSatisfy { letters[$0] != nil } }

    private static func bubble(_ word: String, _ u: Float, _ at: CatFrame.Landmarks, _ c: CGContext, _ area: CGRect) {
        let alpha = saturate(min(u / 0.10, (0.98 - u) / 0.10))
        let beat = 0.84 + 0.20 * pow(0.5 + 0.5 * wave(u * 2.2 - 0.05), 2)
        let s = CGFloat((0.72 + 0.28 * min(1, u / 0.14) + 0.03 * wave(u * 3)) * beat)
        var x = CGFloat(at.headTop.x) - 0.76, y = CGFloat(at.headTop.y) - 0.92
        // Near an edge of the screen the bubble slides back into view, and near the top it drops to the cat's side.
        x = min(max(x, area.minX + 1.12), area.maxX - 1.12)
        let dropped = y < area.minY + 0.5
        if dropped { y = area.minY + 0.5; x = CGFloat(at.head.x) < area.minX + 2.9 ? CGFloat(at.head.x) + 1.75 : CGFloat(at.head.x) - 1.75 }

        c.saveGState()
        defer { c.restoreGState() }
        c.setAlpha(CGFloat(alpha))
        c.translateBy(x: x, y: y)
        c.scaleBy(x: s, y: s)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -0.52, y: 0.33))
        p.addCurve(to: CGPoint(x: -0.93, y: -0.17), control1: CGPoint(x: -0.98, y: 0.28), control2: CGPoint(x: -1.03, y: -0.03))
        p.addCurve(to: CGPoint(x: 0.72, y: -0.29), control1: CGPoint(x: -0.76, y: -0.44), control2: CGPoint(x: 0.28, y: -0.47))
        p.addCurve(to: CGPoint(x: 0.66, y: 0.30), control1: CGPoint(x: 1.10, y: -0.12), control2: CGPoint(x: 1.06, y: 0.19))
        p.addCurve(to: CGPoint(x: -0.52, y: 0.33), control1: CGPoint(x: 0.36, y: 0.41), control2: CGPoint(x: -0.20, y: 0.42))
        p.closeSubpath()
        let overlap = CGMutablePath()  // where the brush ran past its own start
        overlap.move(to: CGPoint(x: -0.68, y: -0.275))
        overlap.addQuadCurve(to: CGPoint(x: -0.36, y: -0.375), control: CGPoint(x: -0.52, y: -0.345))
        stroke(p, 0.17, paper, c)
        fill(p, white, c)
        stroke(p, 0.055, ink, c)
        stroke(overlap, 0.034, ink, c)
        if !dropped {
            for (cx, cy, rx, ry) in [(0.31, 0.50, 0.115, 0.088), (0.45, 0.685, 0.062, 0.055)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                let o = CGPath(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2), transform: nil)
                stroke(o, 0.15, paper, c)
                fill(o, white, c)
                stroke(o, 0.042, ink, c)
            }
        }
        c.rotate(by: -0.015)
        let known = word.compactMap { letters[$0] }, wide = known.reduce(0) { $0 + $1.advance }
        let h = min(0.35, 1.575 / max(wide, 0.1)), jitter: [CGFloat] = [0, 0.03, -0.02, 0.02, -0.05]
        var px = -wide * h / 2
        for (i, glyph) in known.enumerated() {
            for points in glyph.strokes {
                let path = CGMutablePath()
                path.addLines(between: points.map { CGPoint(x: px + $0.0 * h, y: -0.02 - h / 2 + ($0.1 + jitter[i % jitter.count]) * h) })
                stroke(path, 0.076, ink, c)
            }
            px += glyph.advance * h
        }
    }

    // MARK: Purr

    private static func wobble(_ u: Float, _ at: CatFrame.Landmarks, _ c: CGContext) {
        let fade = saturate(min(u / 0.08, (1 - u) / 0.08))
        let gray = CGColor(srgbRed: 0.553, green: 0.553, blue: 0.545, alpha: 1)
        for side in [-1, 1] as [Float] {
            for i in 0..<3 {
                let shake = 0.015 * wave(u * 20 + Float(i) * 0.3)
                let x = side * (1.03 + Float(i) * 0.11) + shake + at.head.x * 0.3, h = [0.25, 0.28, 0.30][i] as CGFloat
                let p = CGMutablePath()
                p.move(to: CGPoint(x: CGFloat(x), y: -0.93 - h))
                p.addQuadCurve(to: CGPoint(x: CGFloat(x), y: -0.93 + h), control: CGPoint(x: CGFloat(x + side * 0.09), y: -0.93))
                c.saveGState()
                c.setAlpha(CGFloat(fade) * [0.85, 0.75, 0.28][i])
                stroke(p, 0.04, gray, c)
                c.restoreGState()
            }
        }
    }

    private static func hearts(_ u: Float, _ at: CatFrame.Landmarks, _ c: CGContext) {
        for i in 0..<4 {
            let n = Float(i), t = fract(u * 2 + n / 4), side: Float = i % 2 == 0 ? -1 : 1
            if u * 2 + n / 4 < 1, i > 0, u < 0.12 { continue }  // none are half way up when the purr begins
            let x = side * (0.55 + (0.16 * n).truncatingRemainder(dividingBy: 0.5)) + 0.08 * wave(t * 1.3 + n * 0.3) + at.head.x * 0.35
            let size = (0.095 + 0.03 * Float((i * 7) % 3)) * min(1, t * 5)
            heart(at: CGPoint(x: CGFloat(x), y: CGFloat(-(1.75 + t * 0.95))), size: CGFloat(size), angle: CGFloat(0.15 * wave(t + n * 0.4)), alpha: CGFloat(saturate(min((1 - t) * 2.2, (1 - u) * 12))), c)
        }
    }

    private static func heart(at p: CGPoint, size: CGFloat, angle: CGFloat, alpha: CGFloat, _ c: CGContext) {
        let h = CGMutablePath()
        h.move(to: CGPoint(x: 0, y: 0.95))
        h.addCurve(to: CGPoint(x: -1, y: -0.38), control1: CGPoint(x: -0.35, y: 0.55), control2: CGPoint(x: -1, y: 0.15))
        h.addCurve(to: CGPoint(x: 0, y: -0.45), control1: CGPoint(x: -1, y: -0.95), control2: CGPoint(x: -0.25, y: -1.05))
        h.addCurve(to: CGPoint(x: 1, y: -0.38), control1: CGPoint(x: 0.25, y: -1.05), control2: CGPoint(x: 1, y: -0.95))
        h.addCurve(to: CGPoint(x: 0, y: 0.95), control1: CGPoint(x: 1, y: 0.15), control2: CGPoint(x: 0.35, y: 0.55))
        h.closeSubpath()
        c.saveGState()
        c.setAlpha(alpha)
        c.translateBy(x: p.x, y: p.y)
        c.rotate(by: angle)
        c.scaleBy(x: size, y: size)
        stroke(h, 0.5, paper, c)
        fill(h, amber, c)
        c.restoreGState()
    }

    // MARK: Sleep

    private static func zzz(_ u: Float, _ alpha: Float, _ at: CatFrame.Landmarks, _ c: CGContext) {
        let gray = CGColor(srgbRed: 0.29, green: 0.29, blue: 0.282, alpha: 1)
        for i in 0..<3 {
            let t = fract(u + Float(i) / 3), z = CGFloat(0.055 + 0.085 * t)
            let p = CGMutablePath()
            p.addLines(between: [CGPoint(x: -z * 0.75, y: -z), CGPoint(x: z, y: -z), CGPoint(x: -z, y: z), CGPoint(x: z * 0.75, y: z)])
            c.saveGState()
            c.setAlpha(CGFloat(alpha * min(1, t * 6) * min(1, (1 - t) * 2.4)))
            c.translateBy(x: CGFloat(at.head.x + 0.58 + 0.26 * t), y: CGFloat(at.head.y - 0.54 - 0.62 * t))
            stroke(p, 0.10, paper, c)
            stroke(p, 0.036, gray, c)
            c.restoreGState()
        }
    }

    // MARK: Swat

    /// Progress of the scratch lines while a paw is on the ground, or nil before and after.
    private static func strike(_ u: Float) -> Float? {
        let t = (u - 0.41) / 0.27
        return t > 0 && t < 1 ? t : nil
    }

    private static func scratch(_ u: Float, _ paw: Vec2, _ heading: Float, _ c: CGContext) {
        guard let t = strike(u) else { return }
        c.saveGState()
        c.setAlpha(CGFloat(saturate((1 - t) * 2.2)))
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        let dark = CGColor(srgbRed: 0.14, green: 0.14, blue: 0.14, alpha: 1)
        for i in -2...2 {
            let a = radians(heading - 7) - Float(i) * 0.56, length = Float([0.15, 0.11, 0.19, 0.17, 0.22][i + 2])
            let near = 0.34 + 0.05 * t, far = near + length * (1 - 0.35 * t), dir = Vec2(cos(a), sin(a) * 0.5)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: CGFloat(paw.x + dir.x * near), y: CGFloat(paw.y + 0.07 + dir.y * near)))
            p.addLine(to: CGPoint(x: CGFloat(paw.x + dir.x * far), y: CGFloat(paw.y + 0.07 + dir.y * far)))
            stroke(p, 0.125, paper, c)
            stroke(p, 0.052, dark, c)
        }
        c.endTransparencyLayer()
        c.restoreGState()
    }

    // MARK: Dizzy

    private static func stars(_ u: Float, _ at: CatFrame.Landmarks, _ c: CGContext) {
        let alpha = saturate((u - 0.56) * 14) * saturate((0.97 - u) * 16)
        for i in 0..<5 {
            let a = (Float(i) / 5 + u * 1.9) * 2 * .pi, r = CGFloat(i % 2 == 0 ? 0.100 : 0.082)
            let star = CGMutablePath()
            star.addLines(between: (0..<10).map { k in
                let b = CGFloat(k) * .pi / 5 - .pi / 2, q = k % 2 == 0 ? r : r * 0.46
                return CGPoint(x: q * cos(b), y: q * sin(b))
            })
            star.closeSubpath()
            c.saveGState()
            c.setAlpha(CGFloat(alpha))
            c.translateBy(x: CGFloat(at.head.x + 0.16 + 0.57 * cos(a)), y: CGFloat(at.head.y - 0.87 + 0.22 * sin(a)))
            stroke(star, 0.05, paper, c)
            fill(star, amber, c)
            c.restoreGState()
        }
    }

    private static func stroke(_ p: CGPath, _ width: CGFloat, _ color: CGColor, _ c: CGContext) {
        c.addPath(p)
        c.setLineWidth(width)
        c.setStrokeColor(color)
        c.strokePath()
    }

    private static func fill(_ p: CGPath, _ color: CGColor, _ c: CGContext) {
        c.addPath(p)
        c.setFillColor(color)
        c.fillPath()
    }
}

extension CGContext {
    /// A transparent bitmap with y pointing down.
    public static func canvas(width: Int, height: Int) -> CGContext? {
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)
        c?.translateBy(x: 0, y: CGFloat(height))
        c?.scaleBy(x: 1, y: -1)
        return c
    }

    /// Draws an image the right way up in a context whose y points down.
    func drawUpright(_ image: CGImage, in r: CGRect) {
        saveGState()
        translateBy(x: r.minX, y: r.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: r.size))
        restoreGState()
    }
}

extension CatRenderer {
    /// The cat together with its hand-drawn effects, for tiles, icons and documentation.
    /// - Parameters:
    ///   - scale: pixels per cat unit.
    ///   - origin: the cat's ground point in pixels from the top left.
    ///   - disc: strength of the amber disc under the cat, from 0 to 1.
    ///   - still: leaves out hearts, which only make sense when they move.
    public func portrait(_ clip: Clip, at u: Float, heading: Float = 135, pet: Pet = .black, width: Int, height: Int, scale: Float, origin: Vec2, disc: Float = 0, effects: Bool = true, still: Bool = false) -> CGImage? {
        let frame = CatFrame(pose: pet.poses(clip, u), heading: heading, pet: pet, spinner: clip == .loading ? fract(floor(u * 16) / 8) : nil)
        guard let c = CGContext.canvas(width: width, height: height), let cat = image(frame, width: width, height: height, scale: scale, origin: origin) else { return nil }
        if disc > 0 {
            let r = CGSize(width: 1.30 * CGFloat(scale), height: 0.50 * CGFloat(scale))
            c.setFillColor(CGColor(srgbRed: 0.898, green: 0.706, blue: 0.227, alpha: CGFloat(disc)))
            c.fillEllipse(in: CGRect(x: CGFloat(origin.x) - r.width, y: CGFloat(origin.y) - r.height, width: r.width * 2, height: r.height * 2))
        }
        c.drawUpright(cat, in: CGRect(x: 0, y: 0, width: width, height: height))
        if effects {
            c.translateBy(x: CGFloat(origin.x), y: CGFloat(origin.y))
            c.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
            Effects.draw(clip, at: u, on: frame, in: c, still: still)
        }
        return c.makeImage()
    }
}
