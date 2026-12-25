import CoreGraphics
import Foundation
import simd

/// A ball of yarn that can be dragged, thrown and batted about. Positions are in points with y pointing down.
public struct Yarn {
    /// Radius at normal size.
    public static let radius: Float = 18.5
    /// Everything drawn stays within this distance of the center.
    public static let reach: Float = 74

    public private(set) var position: Vec2
    public private(set) var velocity = Vec2.zero
    public private(set) var isHeld = false
    /// Where the ball may roll: x and y are the smallest coordinates, z and w the largest.
    public var bounds: Vec4

    private var spin: Float = 0
    private var grip = Vec2.zero
    private var history: [(time: Float, at: Vec2)] = []
    private var clock: Float = 0
    private var thread: [Vec2]

    /// How the loose end lies when the ball is at rest, from the ball's center in radiuses.
    private static let curl: [Vec2] = [(-0.50, 0.78), (-0.74, 0.92), (-0.62, 1.09), (-0.28, 1.14), (0.07, 1.22), (0.11, 1.40), (-0.05, 1.56), (0.07, 1.71), (0.42, 1.74)].map { Vec2($0.0, $0.1) }

    public init(at p: Vec2, bounds: Vec4) {
        position = p
        self.bounds = bounds
        thread = Yarn.curl.map { p + $0 * Yarn.radius }
    }

    public var isMoving: Bool { isHeld || simd_length(velocity) > 3 || settling }
    private var settling = false

    public mutating func grab(at p: Vec2) {
        isHeld = true
        grip = position - p
        velocity = .zero
        history = [(clock, position)]
    }

    /// The ball stays exactly under the pointer: no lag, no easing.
    public mutating func drag(to p: Vec2) {
        guard isHeld else { return }
        move(to: p + grip)
        history.append((clock, position))
        history.removeAll { clock - $0.time > 0.08 }
    }

    /// Lets go, throwing the ball at the speed it had over the last few hundredths of a second.
    public mutating func release() {
        guard isHeld else { return }
        isHeld = false
        if let first = history.first, clock - first.time > 0.008 { velocity = (position - first.at) / (clock - first.time) }
        let speed = simd_length(velocity)
        if speed > 2200 { velocity *= 2200 / speed }
        history = []
    }

    public mutating func bat(_ push: Vec2) { if !isHeld { velocity += push } }

    private mutating func move(to p: Vec2) {
        var q = p
        let m = Yarn.radius + 4
        q.x = clamp(q.x, bounds.x + m, max(bounds.x + m, bounds.z - m))
        q.y = clamp(q.y, bounds.y + m, max(bounds.y + m, bounds.w - m))
        spin += (q.x - position.x) / Yarn.radius
        position = q
    }

    public mutating func step(_ dt: Float) {
        clock += dt
        if !isHeld {
            velocity *= exp(-dt * 1.7)
            if simd_length(velocity) < 3 { velocity = .zero }
            let wanted = position + velocity * dt
            move(to: wanted)
            if position.x != wanted.x { velocity.x *= -0.6 }
            if position.y != wanted.y { velocity.y *= -0.6 }
        }
        // The loose end trails behind like a chain, each link within reach of the one before. When the ball slows down it curls up again.
        let calm = 1 - exp(-dt * 7 * (1 - ramp(20, 160, isHeld ? 200 : simd_length(velocity))))
        thread[0] = position + Yarn.curl[0] * Yarn.radius
        for i in 1..<thread.count {
            thread[i] += (position + Yarn.curl[i] * Yarn.radius - thread[i]) * calm
            let reach = simd_distance(Yarn.curl[i], Yarn.curl[i - 1]) * Yarn.radius * 1.15, d = thread[i] - thread[i - 1], l = simd_length(d)
            if l > reach { thread[i] = thread[i - 1] + d / l * reach }
        }
        settling = simd_distance(thread[thread.count - 1], position + Yarn.curl[thread.count - 1] * Yarn.radius) > 0.3
    }

    /// Draws the ball into a context whose origin is the ball's center and whose y points down.
    public func draw(in c: CGContext) {
        let R = CGFloat(Yarn.radius), cream = Effects.paper
        let yellow = CGColor(srgbRed: 0.902, green: 0.710, blue: 0.227, alpha: 1), brown = CGColor(srgbRed: 0.710, green: 0.525, blue: 0.086, alpha: 1)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        let line = { (path: CGPath, width: CGFloat, color: CGColor) in c.addPath(path); c.setLineWidth(width); c.setStrokeColor(color); c.strokePath() }

        // A soft shadow. A gradient is much faster than a blur.
        if let space = CGColorSpace(name: CGColorSpace.sRGB), let fade = CGGradient(colorSpace: space, colorComponents: [0, 0, 0, 0.24, 0, 0, 0, 0.16, 0, 0, 0, 0], locations: [0, 0.55, 1], count: 3) {
            c.saveGState()
            c.translateBy(x: R * 0.72, y: R * 0.96)
            c.scaleBy(x: 1, y: 0.44)
            c.drawRadialGradient(fade, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: R * 1.15, options: [])
            c.restoreGState()
        }

        let loose = CGMutablePath(), t = thread.map { CGPoint(x: CGFloat($0.x - position.x), y: CGFloat($0.y - position.y)) }
        loose.move(to: t[0])
        for i in 1..<t.count - 2 { loose.addQuadCurve(to: CGPoint(x: (t[i].x + t[i + 1].x) / 2, y: (t[i].y + t[i + 1].y) / 2), control: t[i]) }
        loose.addQuadCurve(to: t[t.count - 1], control: t[t.count - 2])
        line(loose, 6, cream)
        c.setFillColor(cream)
        c.fillEllipse(in: CGRect(x: -R * 1.13, y: -R * 1.13, width: 2.26 * R, height: 2.26 * R))
        line(loose, 2.1, CGColor(srgbRed: 0.875, green: 0.690, blue: 0.235, alpha: 1))

        let disc = CGPath(ellipseIn: CGRect(x: -R, y: -R, width: 2 * R, height: 2 * R), transform: nil)
        c.saveGState()
        c.addPath(disc)
        c.clip()
        c.setFillColor(yellow)
        c.fill(CGRect(x: -R, y: -R, width: 2 * R, height: 2 * R))
        c.rotate(by: CGFloat(spin))
        c.scaleBy(x: R, y: R)
        let strands = CGMutablePath()
        func strand(_ a: (CGFloat, CGFloat), _ bend: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) {
            strands.move(to: CGPoint(x: a.0, y: a.1))
            strands.addQuadCurve(to: CGPoint(x: b.0, y: b.1), control: CGPoint(x: bend.0, y: bend.1))
        }
        // Across, from the left.
        strand((-1.0, -0.62), (-0.2, -0.82), (0.50, -0.70))
        strand((-1.0, -0.48), (-0.2, -0.54), (0.46, -0.40))
        strand((-1.0, -0.20), (-0.2, -0.24), (0.42, -0.13))
        strand((-1.0, 0.08), (-0.2, 0.02), (0.38, 0.13))
        strand((-1.0, 0.40), (-0.3, 0.27), (0.28, 0.41))
        // Down the right side, over the ends of the others.
        strand((0.48, -0.74), (0.82, -0.12), (0.26, 0.42))
        strand((0.66, -0.76), (1.06, 0.02), (0.40, 0.66))
        strand((0.80, -0.62), (1.18, 0.14), (0.56, 0.78))
        // Short ends at the bottom and the top.
        strand((-0.64, 0.42), (-0.60, 0.62), (-0.46, 0.80))
        strand((-0.40, 0.40), (-0.36, 0.68), (-0.20, 0.92))
        strand((-0.15, 0.40), (-0.10, 0.70), (0.06, 0.96))
        strand((0.08, 0.42), (0.16, 0.70), (0.34, 0.92))
        strand((-0.24, -0.82), (-0.18, -0.92), (-0.06, -0.98))
        strand((-0.02, -0.80), (0.05, -0.90), (0.16, -0.97))
        strand((0.20, -0.78), (0.26, -0.86), (0.36, -0.92))
        line(strands, 0.085, brown)
        c.restoreGState()
        line(CGPath(ellipseIn: CGRect(x: -R * 0.975, y: -R * 0.975, width: 1.95 * R, height: 1.95 * R), transform: nil), R * 0.05, brown)
    }
}
