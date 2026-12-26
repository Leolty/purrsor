import simd

/// How the cat moves, as far as that is a matter of taste. The app has a slider for each of these.
public struct Feel: Codable, Hashable, Sendable {
    /// How far a fast pointer gets away from it. 1 is usual, and with 0 it stays close behind.
    public var chase: Float = 1
    /// How long it gets while something pulls it along. 1 is usual, and with 0 it keeps its shape.
    public var stretch: Float = 1
    /// Seconds after the pointer has stopped until it turns its face to you.
    public var turn: Float = 0.6

    public init() {}

    public static let chases: ClosedRange<Float> = 0...2, stretches: ClosedRange<Float> = 0...2, turns: ClosedRange<Float> = 0.2...2

    /// How many points a pointer of some speed gets ahead of the cat. A slow one doesn't get away at all, and nobody loses it out of sight.
    func lead(at pace: Float) -> Float { chase * 250 * (1 - exp(-max(0, pace - 260) / 1100)) }
}

// MARK: - Holding on and stopping

extension Pet {
    /// Both front paws on something that is being dragged.
    /// - Parameters:
    ///   - u: how far it is through `.stretch`, from 0 to 1.
    ///   - pull: how hard it is pulled along. At 0 it stands and tugs, at 1 it is stretched out long.
    ///   - up: 0 when what it holds is on the ground in front of it, 1 when it hangs from it.
    ///   - steps: where its hind feet are in their stride, and how large their steps are.
    public func hold(at u: Float, pull: Float, up: Float, steps: (phase: Float, size: Float)) -> Pose {
        var low = poses(.stretch, u)
        func add(_ p: inout Pose, _ changes: KeyValuePairs<Channel, Float>, _ t: Float) { for (c, v) in changes { p[c] += v * t } }
        add(&low, [
            .frontLeftF: 0.34, .frontRightF: 0.34, .chestF: 0.20, .chestU: -0.05, .chestR: -0.05, .headF: 0.27, .headU: -0.05, .headPitch: 6, .earSpread: 18,
            .pelvisF: -0.30, .pelvisU: -0.33, .pelvisR: -0.05, .hindLeftF: -1.02, .hindRightF: -0.80, .hindLeftL: 0.08, .hindRightL: -0.10, .tailRoot: 16, .tailTip: -26, .tailU: 0.06,
        ], pull)
        var high = low
        // Paws together above the head, looking up at what they hold.
        let chest: Float = 0.92 + 0.12 * pull
        for (c, v) in [(Channel.chestF, 0.16), (.chestU, chest), (.headF, 0.24), (.headU, chest + 0.38), (.headPitch, 14), (.pelvisF, -0.20 - 0.06 * pull), (.pelvisU, 0.60),
                       (.frontLeftF, 0.42), (.frontRightF, 0.42), (.frontLeftL, 0.60), (.frontRightL, -0.60), (.frontLeftU, chest + 1.0), (.frontRightU, chest + 1.0),
                       (.hindLeftF, -0.30 - 0.75 * pull), (.hindRightF, -0.26 - 0.35 * pull), (.tailRoot, 150 + 20 * pull), (.tailTip, 100 + 40 * pull)] as [(Channel, Float)] { high[c] = v }
        var p = Pose.mix(low, high, up)
        for (foot, delay) in [(Channel.hindLeftF, Float(0)), (.hindRightF, 0.5)] {
            p.values[foot.rawValue] += 0.20 * steps.size * wave(steps.phase + delay + 0.25)
            p.values[foot.rawValue + 2] += 0.14 * steps.size * max(0, -wave(steps.phase + delay))
        }
        return p
    }

    /// Where the paws are that hold something, in the character's own frame.
    public func grip(_ p: Pose) -> Vec3 {
        func at(_ c: Channel) -> Vec3 { Vec3(p.values[c.rawValue], p.values[c.rawValue + 1], p.values[c.rawValue + 2] + build.leg.z) }
        return (at(.frontLeftF) + at(.frontRightF)) / 2 + Vec3(build.limb.w, 0, 0)
    }

    /// Jumps at the pointer. From -1 to 0 it ducks, and from 0 to 1 it is in the air.
    func lunge(at u: Float, height: Float) -> Pose {
        let stands = poses(.idle, 0)
        func pose(_ changes: KeyValuePairs<Channel, Float>) -> Pose { var p = stands; for (c, v) in changes { p[c] += v }; return p }
        let ducks = pose([.pelvisF: 0.02, .pelvisU: -0.27, .chestF: -0.06, .chestU: -0.30, .headF: 0.02, .headU: -0.46, .headPitch: 5, .hindLeftF: 0.20, .hindRightF: 0.12, .frontLeftF: 0.02, .frontRightF: 0.12, .tailRoot: 38, .tailTip: 60])
        if u < 0 { return .mix(stands, ducks, ease(min(1, (u + 1) * 1.6))) }
        let takesOff = pose([.pelvisF: 0.02, .pelvisU: -0.10, .chestF: 0.12, .chestU: 0.26, .headF: 0.12, .headU: 0.22, .headPitch: 8, .frontLeftF: 0.42, .frontRightF: 0.30, .frontLeftU: 0.62, .frontRightU: 0.50, .hindLeftF: -0.42, .hindRightF: -0.30, .tailRoot: 30, .tailTip: 60, .earSpread: 14])
        let flies = pose([.pelvisF: -0.14, .pelvisU: 0.02, .chestF: 0.20, .chestU: 0.06, .headF: 0.26, .headU: -0.04, .headPitch: 6, .frontLeftF: 0.76, .frontRightF: 0.68, .frontLeftU: 0.50, .frontRightU: 0.42, .hindLeftF: -0.66, .hindRightF: -0.56, .hindLeftU: 0.26, .hindRightU: 0.36, .tailRoot: 40, .tailTip: 84, .earSpread: 18])
        let lands = pose([.pelvisF: 0.02, .pelvisU: 0.12, .chestF: 0.08, .chestU: -0.16, .headF: 0.14, .headU: -0.30, .headPitch: -4, .frontLeftF: 0.40, .frontRightF: 0.48, .hindLeftF: 0.10, .hindRightF: 0.20, .hindLeftU: 0.34, .hindRightU: 0.26, .tailRoot: -14, .tailTip: 10, .earSpread: 10])
        var p = u < 0.55 ? Pose.mix(.mix(ducks, takesOff, ramp(0, 0.28, u)), flies, ease(ramp(0.22, 0.55, u))) : .mix(flies, lands, ease(ramp(0.6, 1, u)))
        p[.shiftU] += height * 4 * u * (1 - u)
        return p
    }

    /// Digs its paws in to stop after that.
    func skid() -> Pose {
        var p = poses(.idle, 0)
        for (c, v) in [(Channel.pelvisF, 0.10), (.pelvisU, -0.19), (.chestF, -0.13), (.chestU, 0.01), (.headF, -0.15), (.headU, 0.02), (.headPitch, 9), (.earSpread, 12), (.frontLeftF, 0.17), (.frontRightF, 0.24), (.hindLeftF, 0.36), (.hindRightF, 0.46), (.tailRoot, -20), (.tailTip, -26)] as [(Channel, Float)] { p[c] += v }
        return p
    }
}
