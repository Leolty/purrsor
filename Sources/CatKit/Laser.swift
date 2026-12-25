import CoreGraphics

/// The red dot that is the pointer: a click lands exactly in its middle. The cat is after it.
///
/// It is as large as the gray dot in the original's video, with the same pale outline as the cat, so that it can be seen on any background.
public enum Laser {
    /// Radius with the outline, in points at normal size.
    public static let radius: CGFloat = 5.1
    /// Everything drawn stays within this distance of the middle.
    public static let reach: CGFloat = 9.5

    /// A large cat gets a larger dot, but not in full proportion: it is still a pointer.
    public static func scale(for size: Double) -> CGFloat { CGFloat(size.squareRoot()) }

    /// Draws the dot around the origin.
    public static func draw(in c: CGContext) {
        if let space = CGColorSpace(name: CGColorSpace.sRGB),
           let glow = CGGradient(colorSpace: space, colorComponents: [1, 0.12, 0.10, 0.50, 1, 0.12, 0.10, 0.22, 1, 0.12, 0.10, 0], locations: [0, 0.4, 1], count: 3) {
            c.drawRadialGradient(glow, startCenter: .zero, startRadius: radius - 0.9, endCenter: .zero, endRadius: 9, options: [])
        }
        func disc(_ r: CGFloat, _ color: CGColor) {
            c.setFillColor(color)
            c.fillEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
        }
        disc(radius, Effects.paper)
        disc(3.75, CGColor(srgbRed: 1, green: 0.16, blue: 0.13, alpha: 1))
    }
}
