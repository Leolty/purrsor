import CoreGraphics
import Foundation
import simd

/// The mark that is the pointer. A click lands exactly in its middle, and its shape says what a click would do. The cat is after it.
///
/// It has the same pale outline as the cat, so that it can be seen on any background, and it is the same size next to a small cat and a large one. A light color gets a black edge as well, because it would be lost inside that outline. It stays in the middle of every shape, and what is added to it has the color of the edge.
public struct Laser: Equatable {
    public enum Shape: Equatable, Sendable {
        case dot
        /// Over a link or a button: a dot in a ring.
        case target
        /// Over text: an I-beam with the dot as a bead on it.
        case beam
        /// One of the Mac's own shapes, such as a resize arrow, is shown in its place.
        case picture
    }

    /// The color of the cat's eyes and of the yarn.
    public static let amber = Vec3(0.95, 0.70, 0.20)
    /// Everything drawn stays within this distance of the middle.
    public static let reach: CGFloat = 14

    private static let disc: CGFloat = 3.75, outline: CGFloat = 1.35, border: CGFloat = 0.9
    /// The dot in the ring, the middle of the ring's line, and that line's width.
    private static let bull: CGFloat = 3, ring: CGFloat = 5.6, line: CGFloat = 1.4
    /// The bead on the I-beam.
    private static let bead: CGFloat = 1.8

    /// How far it has turned into each of the other shapes, from 0 to 1.
    private var target = Spring(), beam = Spring(), picture = Spring()

    /// How the dot ends.
    public enum Edge: String, CaseIterable, Codable, Sendable { case sharp, soft, none }

    public var color: Vec3
    /// The color of the edge and of everything that is added to the dot. Without one it is black for a light dot, and a dark dot needs none.
    public var edgeColor: Vec3?
    public var edgeStyle = Edge.sharp
    public init(_ color: Vec3 = Laser.amber) { self.color = color }

    private static func brightness(_ c: Vec3) -> Float { simd_dot(Vec3(pow(c.x, 2.2), pow(c.y, 2.2), pow(c.z, 2.2)), Vec3(0.2126, 0.7152, 0.0722)) }
    public static let paper = Vec3(0.965, 0.965, 0.949)

    /// How much of a black edge the color needs, from 0 to 1.
    private var need: Float { ramp(0.30, 0.38, Laser.brightness(color)) }
    /// How much of an edge it has.
    private var edge: Float { edgeStyle == .none ? 0 : edgeColor == nil ? need : 1 }
    /// For everything that has to stand out from the outline by itself: the ring, the I-beam and the Mac's own shapes. It is the color of the edge, or else the color of the dot, or black instead of a light one.
    public var ink: Vec3 { (edgeStyle == .none ? nil : edgeColor) ?? simd_mix(color, Vec3(repeating: 0.043), Vec3(repeating: need)) }
    /// The outline around all of it: pale like that of the cat, or dark around something light.
    public var rim: Vec3 { Laser.brightness(ink) > 0.45 ? Vec3(repeating: 0.09) : Laser.paper }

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
        let plain = Laser.disc + Laser.border * CGFloat(edge) + Laser.outline, ringed = Laser.ring + Laser.line / 2 + Laser.outline
        return max(plain + (ringed - plain) * CGFloat(self[.target]), plain + (picture - plain) * CGFloat(self[.picture]))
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

        // A disc that stretches into the stem of an I-beam, which then grows its serifs.
        let border = Laser.border * CGFloat(edge), r = mix(Laser.disc + border, Laser.bull, ring), width = mix(2 * r, 1.7, text), height = mix(2 * r, 17, text), corner = min(width, height) / 2
        let shape = CGMutablePath()
        shape.addRoundedRect(in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height), cornerWidth: corner, cornerHeight: corner)
        let serif = mix(0, 7, max(0, text * 1.5 - 0.5)), foot: CGFloat = 1.7
        // A light color stays visible in every shape: as the dot, the middle of the ring or a bead on the stem.
        let core = mix(mix(Laser.disc, Laser.bull - border, ring), Laser.bead, text)
        if border > 0 { shape.addEllipse(in: circle(core + border)) }
        if serif > width {
            for y in [-height / 2, height / 2 - foot] { shape.addRoundedRect(in: CGRect(x: -serif / 2, y: y, width: serif, height: foot), cornerWidth: foot / 2, cornerHeight: foot / 2) }
        }
        func solid(_ v: Vec3, _ alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(v.x), green: CGFloat(v.y), blue: CGFloat(v.z), alpha: alpha) }
        c.setLineJoin(.round)
        c.setLineCap(.round)
        if ring > 0.01 {
            let at = mix(Laser.disc + border, Laser.ring, ring)
            c.setFillColor(solid(rim))
            c.fillEllipse(in: circle(at + Laser.line / 2 + Laser.outline))
            c.setStrokeColor(solid(ink, ring))
            c.setLineWidth(Laser.line)
            c.strokeEllipse(in: circle(at))
        }
        let isSoft = edgeStyle == .soft, pixels = hypot(c.ctm.a, c.ctm.b)
        /// Shadows ignore the scale of everything else.
        func blur(_ radius: CGFloat, _ v: Vec3) { if isSoft { c.setShadow(offset: .zero, blur: radius * pixels, color: solid(v)) } }
        blur(3, rim)
        c.addPath(shape)
        c.setLineWidth(isSoft ? 1 : 2 * Laser.outline)
        c.setStrokeColor(solid(rim))
        c.strokePath()
        // A dot that has no edge but needs one in its other shapes gets it on the way there.
        let body = border > 0 ? ink : simd_mix(color, ink, Vec3(repeating: Float(max(ring, text))))
        blur(2.4, body)
        c.addPath(shape)
        c.setFillColor(solid(body))
        c.fillPath()
        // What is inside the edge.
        guard border > 0 || color != ink else { return }
        blur(1.6, color)
        c.setFillColor(solid(color))
        c.fillEllipse(in: circle(core))
    }

    /// Gives one of the Mac's own pointers the colors of the mark: what is black takes the color of the ink, and what is white takes the shade of the outline. Other colors stay as they are.
    public static func tinted(_ image: CGImage, _ ink: Vec3, _ rim: Vec3 = paper) -> CGImage? {
        guard let c = CGContext.canvas(width: image.width, height: image.height) else { return nil }
        c.drawUpright(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = c.data else { return nil }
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
                    let was = Float(p[i]) / alpha, now = lerp(ink[k], rim[k], high)
                    p[i] = UInt8(clamp((lerp(was, now, strength) * alpha).rounded(), 0, alpha))
                }
            }
        }
        return c.makeImage()
    }
}
