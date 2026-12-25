import simd

/// How someone is built: every size that is the same in all poses. Lengths are in cat units, in the frame of the part they belong to. These are the cat's.
public struct Proportions: Hashable, Sendable {
    public var skull = Vec3(0.460, 0.563, 0.442)
    public var jaw = Vec3(0.324, 0.393, 0.316)
    public var jawAt = Vec3(0.105, 0, -0.084)

    /// How far the belly hangs below the line from hips to chest, and how much rounder it is.
    public var belly = Vec2(0.013, 0.016)

    /// The left ear. The right one mirrors it.
    public var earRoot = Vec3(0.016, 0.299, 0.249)
    public var earTip = Vec3(-0.051, 0.360, 0.836)
    /// Radius at the root and tip, how full the sides are, and how much thinner the ear is from front to back.
    public var earShape = Vec4(0.250, 0.034, 1.84, 1.30)

    /// Leg radius at the hip, knee, foot and toe.
    public var leg = Vec4(0.188, 0.173, 0.139, 0.132)
    /// Hip to the side of the spine, hip below the spine, length of each leg bone, foot to toe.
    public var limb = Vec4(0.189, 0.057, 0.294, 0.090)

    /// Radius at the root and tip, how quickly it narrows (1 is evenly, less is sooner), and how much thicker it is in between, like the tail of a fox.
    public var tail = Vec4(0.111, 0.042, 0.69, 0)
    /// How thick the tail is at some point, from 0 at the root to 1 at the tip.
    func tailRadius(at t: Float) -> Float { lerp(tail.x, tail.y, pow(t, tail.z)) + tail.w * sin(.pi * pow(t, 1.4)) }
    /// The poses say how long the tail is and how round the body. These make all of them longer or rounder at once.
    public var tailLength: Float = 1, girth: Float = 1

    /// How softly parts flow into each other: jaw into skull, ears into skull, head into neck, back of the head into back.
    public var headBlend = Vec4(0.03, 0.10, 0.227, 0.109)
    /// Legs into body, left leg into right leg, tail into body.
    public var bodyBlend = Vec3(0.302, 0.02, 0.216)

    public init() {}
    public static let standard = Proportions()
}
