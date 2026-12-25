import simd

/// One number in a pose. Lengths are in cat units (a standing cat is a little over two units tall), angles in degrees.
/// F is forward, L is the cat's left, U is up.
public enum Channel: Int, CaseIterable {
    case pelvisF, pelvisL, pelvisU, pelvisR
    case chestF, chestL, chestU, chestR
    case headF, headL, headU, headYaw, headPitch, headRoll
    case frontLeftF, frontLeftL, frontLeftU
    case frontRightF, frontRightL, frontRightU
    case hindLeftF, hindLeftL, hindLeftU
    case hindRightF, hindRightL, hindRightU
    /// Angle of the tail above the forward axis, at the root and at the tip.
    case tailRoot, tailTip
    /// Sideways angle of the tail, at the root and at the tip.
    case tailSide, tailCurl
    /// Length of the tail, and where it leaves the pelvis.
    case tailLength, tailF, tailU
    case eyes, mouth
    /// Smiling and dizzy eyes replace the open ones when above one half.
    case happy, dizzy
    case earSpread, earScale
    /// Whole-body rotation about a pivot at height `pivot`, then a shift.
    case yaw, pitch, roll, pivot, shiftF, shiftL, shiftU
    /// 1 when the cat is curled into a ball.
    case ball
}

/// A complete pose, stored as one vector so that blending poses is a single operation.
public struct Pose: Equatable {
    public typealias Storage = SIMD64<Float>
    public var values: Storage

    public init(values: Storage = .zero) { self.values = values }

    /// A pose that differs from `base` only in the listed channels.
    public init(_ base: Pose, _ changes: KeyValuePairs<Channel, Float>) {
        values = base.values
        for (c, v) in changes { values[c.rawValue] = v }
    }

    public subscript(_ c: Channel) -> Float {
        get { values[c.rawValue] }
        set { values[c.rawValue] = newValue }
    }

    public static func mix(_ a: Pose, _ b: Pose, _ t: Float) -> Pose { Pose(values: a.values + (b.values - a.values) * t) }

    /// The same pose seen in a mirror: left and right change places.
    public var mirrored: Pose {
        var p = self
        for (l, r) in [(Channel.frontLeftF, Channel.frontRightF), (.hindLeftF, .hindRightF)] {
            for i in 0..<3 { p.values[l.rawValue + i] = values[r.rawValue + i]; p.values[r.rawValue + i] = values[l.rawValue + i] }
            p.values[l.rawValue + 1].negate()
            p.values[r.rawValue + 1].negate()
        }
        for c in [Channel.pelvisL, .chestL, .headL, .headYaw, .headRoll, .tailSide, .tailCurl, .yaw, .roll, .shiftL] { p[c].negate() }
        return p
    }
}

// MARK: - Key poses

extension Pose {
    static let stand = Pose(Pose(), [
        .pelvisF: -0.44, .pelvisU: 0.75, .pelvisR: 0.335, .chestF: 0.30, .chestU: 0.79, .chestR: 0.40, .headF: 0.57, .headU: 1.30,
        .frontLeftF: 0.45, .frontLeftL: 0.23, .frontRightF: 0.45, .frontRightL: -0.23, .hindLeftF: -0.44, .hindLeftL: 0.245, .hindRightF: -0.44, .hindRightL: -0.245,
        .tailRoot: 125, .tailTip: 66, .tailLength: 1.36, .tailF: -0.32, .tailU: 0.09, .eyes: 1, .earScale: 1, .pivot: 0.7,
    ])
    static let sit = Pose(stand, [
        .pelvisF: -0.04, .pelvisU: 0.35, .pelvisR: 0.63, .chestF: 0.04, .chestU: 0.82, .chestR: 0.46, .headF: 0.29, .headU: 1.52, .headYaw: 28, .headPitch: 7, .headRoll: 8,
        .frontLeftF: 0.34, .frontLeftL: 0.27, .frontRightF: 0.50, .frontRightL: -0.12, .hindLeftF: -0.12, .hindLeftL: 0.30, .hindRightF: -0.12, .hindRightL: -0.20,
        .tailRoot: 180, .tailTip: 184, .tailSide: 34, .tailCurl: 68, .tailLength: 1.30, .tailF: -0.28, .tailU: -0.28,
    ])
    /// On the way from sitting to lying.
    static let settle = Pose(stand, [
        .pelvisF: -0.31, .pelvisU: 0.34, .pelvisR: 0.41, .chestF: 0.13, .chestU: 0.58, .chestR: 0.42, .headF: 0.48, .headU: 0.90, .headYaw: 16, .headPitch: -8,
        .frontLeftF: 0.62, .frontLeftL: 0.19, .frontRightF: 0.72, .frontRightL: -0.14, .hindLeftF: -0.06, .hindRightF: -0.14, .hindRightL: -0.26,
        .tailRoot: 208, .tailTip: 200, .tailSide: 24, .tailCurl: 40, .tailLength: 1.12, .tailF: -0.30, .tailU: -0.10,
    ])
    static let loaf = Pose(stand, [
        .pelvisF: -0.43, .pelvisU: 0.29, .pelvisR: 0.42, .chestF: 0.10, .chestU: 0.32, .chestR: 0.38, .headF: 0.40, .headU: 0.55, .headYaw: 24, .headPitch: -4,
        .frontLeftF: 0.42, .frontLeftL: 0.17, .frontRightF: 0.42, .frontRightL: -0.17, .hindLeftF: -0.22, .hindLeftL: 0.26, .hindRightF: -0.22, .hindRightL: -0.28,
        .tailRoot: 180, .tailTip: 180, .tailSide: 70, .tailCurl: 206, .tailLength: 1.14, .tailF: -0.10, .tailU: -0.19,
    ])
    static let sleep = Pose(loaf, [.pelvisU: 0.31, .headF: 0.54, .headU: 0.46, .headYaw: 20, .headPitch: -13, .chestU: 0.30, .frontLeftF: 0.30, .frontRightF: 0.30, .eyes: 0])
    /// Just up, still low to the ground.
    static let crouch = Pose(stand, [
        .pelvisF: -0.41, .pelvisU: 0.64, .chestF: 0.23, .chestU: 0.52, .chestR: 0.38, .headF: 0.50, .headU: 0.94, .frontLeftF: 0.65, .frontRightF: 0.65,
        .tailRoot: 159, .tailTip: 145, .tailLength: 1.28, .tailF: -0.35, .tailU: 0.02,
    ])
    /// Front down, tail up: stretching, or tugging at something.
    static let bow = Pose(stand, [
        .pelvisF: -0.53, .pelvisU: 0.81, .pelvisR: 0.36, .chestF: 0.19, .chestU: 0.54, .chestR: 0.42, .headF: 0.50, .headU: 0.80,
        .frontLeftF: 1.06, .frontLeftL: 0.18, .frontRightF: 1.06, .frontRightL: -0.14, .hindLeftF: -0.55, .hindLeftL: 0.27, .hindRightF: -0.55, .hindRightL: -0.26,
        .tailRoot: 115, .tailTip: 84, .tailLength: 1.28, .tailF: -0.25, .tailU: 0.11,
    ])
    /// Both paws up, standing on the hind legs.
    static let raiseBoth = Pose(stand, [
        .pelvisF: -0.40, .pelvisU: 0.51, .pelvisR: 0.42, .chestF: 0.05, .chestU: 0.90, .chestR: 0.41, .headF: 0.10, .headU: 1.55, .headYaw: 9, .headPitch: 6,
        .frontLeftF: 0.04, .frontLeftL: 0.90, .frontLeftU: 1.30, .frontRightF: 0.40, .frontRightL: -0.91, .frontRightU: 1.29, .hindLeftF: -0.33, .hindLeftL: 0.40, .hindRightF: -0.41, .hindRightL: -0.18,
        .tailRoot: 105, .tailTip: 57, .tailLength: 1.30, .tailF: -0.27, .tailU: -0.08, .yaw: 16,
    ])
    /// Paws leaving the ground, and coming down.
    static let liftBoth = Pose(stand, [
        .pelvisF: -0.49, .pelvisU: 0.61, .pelvisR: 0.39, .chestF: 0.12, .chestU: 0.74, .chestR: 0.42, .headF: 0.26, .headU: 1.22,
        .frontLeftF: 0.55, .frontLeftL: 0.40, .frontLeftU: 0.43, .frontRightF: 0.50, .frontRightL: -0.32, .frontRightU: 0.33, .tailRoot: 119, .tailTip: 73, .tailU: 0,
    ])
    static let reachBoth = Pose(stand, [
        .pelvisF: -0.51, .pelvisU: 0.70, .pelvisR: 0.38, .chestF: 0.17, .chestU: 0.83, .chestR: 0.41, .headF: 0.34, .headU: 1.25,
        .frontLeftF: 0.87, .frontLeftL: 0.31, .frontLeftU: 0.63, .frontRightF: 0.87, .frontRightL: -0.43, .frontRightU: 0.60, .tailRoot: 141, .tailTip: 85, .tailCurl: 12, .tailU: 0.04,
    ])
    /// One paw up, the other planted.
    static let raiseRight = Pose(stand, [
        .pelvisF: -0.49, .pelvisU: 0.63, .pelvisR: 0.36, .chestF: 0.13, .chestU: 0.92, .chestR: 0.41, .headF: 0.13, .headU: 1.40, .headPitch: 2,
        .frontLeftF: 0.31, .frontLeftL: 0.17, .frontRightF: 0.55, .frontRightL: -0.90, .frontRightU: 1.03, .tailRoot: 124, .tailTip: 70, .tailCurl: 12, .tailLength: 1.30, .tailU: 0.02,
    ])
    static let strikeRight = Pose(stand, [
        .pelvisF: -0.44, .pelvisU: 0.65, .pelvisR: 0.35, .chestF: 0.19, .chestU: 0.73, .chestR: 0.43, .headF: 0.40, .headU: 1.14, .headYaw: -5,
        .frontLeftF: 0.30, .frontLeftL: 0.17, .frontRightF: 0.84, .frontRightL: -0.50, .frontRightU: 0.42, .tailRoot: 125, .tailTip: 80, .tailCurl: 14, .tailLength: 1.31, .tailU: 0, .yaw: 4,
    ])
    static let swatRight = Pose(stand, [
        .pelvisF: -0.40, .pelvisU: 0.73, .chestF: 0.33, .chestU: 0.63, .chestR: 0.41, .headF: 0.63, .headU: 0.94, .headRoll: -4,
        .frontLeftF: 0.45, .frontLeftL: 0.25, .frontRightF: 1.06, .frontRightL: -0.16, .tailRoot: 111, .tailTip: 70, .tailLength: 1.38,
    ])
    static let raiseLeft = raiseRight.mirrored
    static let strikeLeft = strikeRight.mirrored
    static let swatLeft = swatRight.mirrored

    /// Unsteady after spinning.
    static let dizzy = Pose(stand, [
        .pelvisF: -0.46, .pelvisU: 0.63, .pelvisR: 0.33, .chestF: 0.30, .chestU: 0.69, .chestR: 0.38, .headF: 0.50, .headU: 1.06, .headRoll: 9,
        .frontLeftF: 0.28, .frontLeftL: 0.30, .frontRightF: 0.38, .hindLeftF: -0.58, .hindLeftL: 0.30, .hindRightF: -0.56, .hindRightL: -0.33,
        .tailRoot: 123, .tailTip: 82, .tailSide: -12, .tailCurl: 26, .dizzy: 1,
    ])
    static let stagger = Pose(dizzy, [.headU: 0.92, .headF: 0.60, .headRoll: 16, .chestU: 0.62, .frontRightF: 0.88, .frontRightL: -0.34, .frontRightU: 0.30, .roll: 10, .tailTip: 100])
    static let tip = Pose(stand, [
        .pelvisF: -0.38, .pelvisU: 0.51, .pelvisR: 0.35, .chestF: 0.29, .chestU: 0.62, .headF: 0.72, .headU: 1.02, .headYaw: -10, .headRoll: 16,
        .frontLeftF: 0.55, .frontLeftL: 0.26, .frontRightF: 0.62, .frontRightL: -0.27, .hindLeftF: -0.29, .hindRightF: -0.31, .hindRightL: -0.18,
        .tailRoot: 126, .tailTip: 58, .tailCurl: -32, .tailLength: 1.28, .roll: 40, .dizzy: 1,
    ])
    /// On its back with its legs in the air.
    static let flat = Pose(stand, [
        .pelvisF: -0.42, .pelvisU: 0.43, .pelvisR: 0.31, .chestF: 0.21, .chestU: 0.38, .chestR: 0.33, .headF: 0.78, .headU: 0.05, .headYaw: -6, .headPitch: -56,
        .frontLeftF: 0.40, .frontLeftL: 0.21, .frontLeftU: -0.72, .frontRightF: 0.33, .frontRightL: -0.56, .frontRightU: 0.20,
        .hindLeftF: -0.42, .hindLeftL: 0.17, .hindLeftU: -0.61, .hindRightF: -0.40, .hindRightL: -0.63, .hindRightU: 0.15,
        .tailRoot: 179, .tailTip: 162, .tailLength: 1.32, .tailF: -0.34, .tailU: 0.14, .roll: 180, .pivot: 0.42, .yaw: -10, .dizzy: 1,
    ])
    static let ball = Pose(stand, [
        .pelvisF: -0.16, .pelvisU: 0.61, .pelvisR: 0.53, .chestF: 0.14, .chestU: 0.73, .chestR: 0.50, .headF: 0.17, .headU: 0.75, .headPitch: -20,
        .frontLeftF: 0.18, .frontLeftL: 0.13, .frontLeftU: 0.08, .frontRightF: 0.18, .frontRightL: -0.13, .frontRightU: 0.08, .hindLeftF: -0.04, .hindLeftL: 0.18, .hindLeftU: 0.04, .hindRightF: -0.04, .hindRightL: -0.18, .hindRightU: 0.04,
        .tailRoot: 219, .tailTip: 330, .tailLength: 0.62, .tailF: -0.36, .tailU: -0.1, .pivot: 0.66, .ball: 1, .earScale: 0.8,
    ])
    /// Head back, mouth wide open.
    static let meow = Pose(stand, [.chestF: 0.33, .chestU: 0.85, .chestR: 0.38, .headF: 0.62, .headU: 1.38, .headPitch: 13, .tailRoot: 112, .tailTip: 80, .mouth: 1, .happy: 1, .earSpread: 26])
}
