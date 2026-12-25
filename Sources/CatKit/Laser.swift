import CoreGraphics
import Foundation

/// The red mark that is the pointer. A click lands exactly in its middle, and its shape says what a click would do. The cat is after it.
///
/// It has the same pale outline as the cat, so that it can be seen on any background, and it is the same size next to a small cat and a large one.
public struct Laser: Equatable {
    public enum Shape: Equatable, Sendable {
        case dot
        /// Over a link or a button: a dot in a ring.
        case target
        /// Over text: an I-beam.
        case beam
        /// One of the Mac's own shapes, such as a resize arrow, is shown in its place.
        case picture
    }

    /// Radius of the dot with its outline, in points.
    public static let radius: CGFloat = 5.1
    /// Everything drawn stays within this distance of the middle.
    public static let reach: CGFloat = 11

    private static let red: [CGFloat] = [1, 0.16, 0.13]
    private static let disc: CGFloat = 3.75, outline: CGFloat = 1.35
    /// The dot in the ring, the middle of the ring's line, and that line's width.
    private static let bull: CGFloat = 3, ring: CGFloat = 5.6, line: CGFloat = 1.4

    /// How far it has turned into each of the other shapes, from 0 to 1.
    private var target = Spring(), beam = Spring(), picture = Spring()

    public init() {}

    /// How far it has turned into a shape, from 0 to 1.
    public subscript(shape: Shape) -> Float {
        switch shape {
        case .dot: 1 - max(self[.target], self[.beam], self[.picture])
        case .target: saturate(target.x)
        case .beam: saturate(beam.x)
        case .picture: saturate(picture.x)
        }
    }

    /// How much room the mark takes up on either side of its middle, in points.
    /// - Parameter picture: the same for the Mac's own shape, if one is shown.
    public func width(picture: CGFloat) -> CGFloat {
        let ringed = Laser.ring + Laser.line / 2 + Laser.outline
        return max(Laser.radius + (ringed - Laser.radius) * CGFloat(self[.target]), Laser.radius + (picture - Laser.radius) * CGFloat(self[.picture]))
    }

    /// Moves on by one frame. A change takes about a tenth of a second.
    /// - Returns: whether it has to be drawn again.
    @discardableResult public mutating func step(_ dt: Float, towards shape: Shape) -> Bool {
        let before = self
        func move(_ s: inout Spring, _ on: Bool) {
            s.step(to: on ? 1 : 0, omega: 42, dt: dt)
            if abs(s.x - (on ? 1 : 0)) < 0.004, abs(s.v) < 0.1 { s.snap(to: on ? 1 : 0) }
        }
        move(&target, shape == .target)
        move(&beam, shape == .beam)
        move(&picture, shape == .picture)
        return self != before
    }

    /// Goes to a shape at once.
    public mutating func jump(to shape: Shape) {
        target.snap(to: shape == .target ? 1 : 0)
        beam.snap(to: shape == .beam ? 1 : 0)
        picture.snap(to: shape == .picture ? 1 : 0)
    }

    /// Draws the mark around the origin, in points.
    public func draw(in c: CGContext) {
        let ring = CGFloat(self[.target]), text = CGFloat(self[.beam]), away = CGFloat(self[.picture])
        guard away < 0.99 else { return }
        func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
        func circle(_ r: CGFloat) -> CGRect { CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r) }
        c.saveGState()
        defer { c.restoreGState() }
        c.setAlpha(1 - away)
        c.scaleBy(x: 1 - 0.4 * away, y: 1 - 0.4 * away)
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { c.endTransparencyLayer() }

        // The light around it, which would only smudge letters.
        let rim = mix(Laser.radius, Laser.ring + Laser.line / 2 + Laser.outline, ring) - 0.9
        if let space = CGColorSpace(name: CGColorSpace.sRGB),
           let glow = CGGradient(colorSpace: space, colorComponents: [1, 0.12, 0.10, 0.50 * (1 - text), 1, 0.12, 0.10, 0.22 * (1 - text), 1, 0.12, 0.10, 0], locations: [0, 0.4, 1], count: 3) {
            c.drawRadialGradient(glow, startCenter: .zero, startRadius: rim, endCenter: .zero, endRadius: mix(9, Laser.reach, ring), options: .drawsBeforeStartLocation)
        }

        // A disc that stretches into the stem of an I-beam, which then grows its serifs.
        let r = mix(Laser.disc, Laser.bull, ring), width = mix(2 * r, 1.7, text), height = mix(2 * r, 17, text), corner = min(width, height) / 2
        let shape = CGMutablePath()
        shape.addRoundedRect(in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height), cornerWidth: corner, cornerHeight: corner)
        let serif = mix(0, 7, max(0, text * 1.5 - 0.5)), foot: CGFloat = 1.7
        if serif > width {
            for y in [-height / 2, height / 2 - foot] { shape.addRoundedRect(in: CGRect(x: -serif / 2, y: y, width: serif, height: foot), cornerWidth: foot / 2, cornerHeight: foot / 2) }
        }
        let red = CGColor(srgbRed: Laser.red[0], green: Laser.red[1], blue: Laser.red[2], alpha: 1)
        c.setLineJoin(.round)
        c.setLineCap(.round)
        if ring > 0.01 {
            let at = mix(Laser.disc, Laser.ring, ring)
            c.setFillColor(Effects.paper)
            c.fillEllipse(in: circle(at + Laser.line / 2 + Laser.outline))
            c.setStrokeColor(red.copy(alpha: ring) ?? red)
            c.setLineWidth(Laser.line)
            c.strokeEllipse(in: circle(at))
        }
        c.addPath(shape)
        c.setLineWidth(2 * Laser.outline)
        c.setStrokeColor(Effects.paper)
        c.strokePath()
        c.addPath(shape)
        c.setFillColor(red)
        c.fillPath()
    }

    /// Gives one of the Mac's own pointers the colors of the mark: what is black turns red, and what is white takes the shade of the outline. Colors stay as they are.
    public static func tinted(_ image: CGImage) -> CGImage? {
        guard let c = CGContext.canvas(width: image.width, height: image.height) else { return nil }
        c.drawUpright(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = c.data else { return nil }
        let paper: [Float] = [0.965, 0.965, 0.949], red = Laser.red.map { Float($0) }
        for y in 0..<image.height {
            let row = data.advanced(by: y * c.bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for x in 0..<image.width {
                let p = row + 4 * x, alpha = Float(p[3])  // blue, green, red, alpha
                guard alpha > 0 else { continue }
                let blue = Float(p[0]) / alpha, green = Float(p[1]) / alpha, high = max(blue, green, Float(p[2]) / alpha), low = min(blue, green, Float(p[2]) / alpha)
                guard high - low < 0.12 else { continue }
                // Soft shadows are black, too, but hardly there. They stay black.
                let strength = ramp(0.35, 0.75, alpha / 255)
                for (i, k) in [(0, 2), (1, 1), (2, 0)] {
                    let was = Float(p[i]) / alpha, now = lerp(red[k], paper[k], high)
                    p[i] = UInt8(clamp((lerp(was, now, strength) * alpha).rounded(), 0, alpha))
                }
            }
        }
        return c.makeImage()
    }
}
