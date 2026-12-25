import Foundation

/// The cat's animations. Each one turns a position from 0 to 1 into a pose.
public enum Clip: String, CaseIterable, Sendable {
    case idle, walk, run, sit, loading, lieDown, sleep, wake, left, right, both, spin, purr, stretch, meow, roll

    public var title: String {
        switch self {
        case .idle: "Idle"
        case .walk: "Walk"
        case .run: "Run"
        case .sit: "Sit"
        case .loading: "Loading"
        case .lieDown: "Lie down"
        case .sleep: "Sleep"
        case .wake: "Wake up"
        case .left: "Left paw"
        case .right: "Right paw"
        case .both: "Both paws"
        case .spin: "Spin and fall"
        case .purr: "Purr and turn"
        case .stretch: "Stretch"
        case .meow: "Meow"
        case .roll: "Roll"
        }
    }

    /// Seconds from start to end, measured from the original's own frame counter where it shows one.
    public var duration: Float {
        switch self {
        case .idle: 2.4
        case .walk: 0.625
        case .run: 0.38
        case .sit: 3.5
        case .loading: 1.6
        case .lieDown: 1.2
        case .sleep: 3.0
        case .wake: 2.3
        case .left, .right: 0.4
        case .both: 0.5
        case .spin: 2.65
        case .purr: 2.35
        case .stretch: 2.4
        case .meow: 1.0
        case .roll: 0.56
        }
    }

    public var loops: Bool {
        switch self {
        case .lieDown, .wake, .left, .right, .both, .spin, .stretch, .meow: false
        default: true
        }
    }

    /// Whether this is how a mouse button is answered.
    var isSwat: Bool { self == .left || self == .right || self == .both }

    private typealias Key = (time: Float, pose: Pose)

    /// Eases from key to key.
    private static func keyed(_ u: Float, _ keys: [Key]) -> Pose {
        guard let first = keys.first, u > first.time else { return keys[0].pose }
        for i in 1..<keys.count where u <= keys[i].time {
            let (a, b) = (keys[i - 1], keys[i])
            return .mix(a.pose, b.pose, ease((u - a.time) / (b.time - a.time)))
        }
        return keys[keys.count - 1].pose
    }

    /// Moves one foot round its stride: along the ground, then lifted back to the front.
    private static func step(_ p: inout Pose, _ foot: Channel, _ phase: Float, base: Float, reach: Float, lift: Float) {
        p.values[foot.rawValue] = base + reach * cos(phase * 2 * .pi)
        p.values[foot.rawValue + 2] = lift * max(0, -wave(phase))
    }

    public func pose(at u: Float) -> Pose {
        let S = Pose.stand
        switch self {
        case .idle:
            var p = S
            p[.headU] += 0.012 * wave(u); p[.pelvisU] += 0.008 * wave(u + 0.1); p[.chestU] += 0.008 * wave(u)
            p[.tailTip] += 22 * wave(u); p[.tailRoot] += 6 * wave(u + 0.15)
            return p
        case .walk:
            var p = Pose(S, [.pelvisF: -0.47, .pelvisU: 0.735, .pelvisR: 0.33, .chestF: 0.31, .chestU: 0.775, .chestR: 0.395, .headF: 0.59, .headU: 1.27, .tailRoot: 129, .tailTip: 62, .tailLength: 1.28])
            Clip.step(&p, .frontLeftF, u, base: 0.40, reach: 0.23, lift: 0.155)
            Clip.step(&p, .frontRightF, u + 0.515, base: 0.40, reach: 0.23, lift: 0.155)
            Clip.step(&p, .hindRightF, u + 0.735, base: -0.44, reach: 0.215, lift: 0.13)
            Clip.step(&p, .hindLeftF, u + 0.27, base: -0.44, reach: 0.215, lift: 0.13)
            p[.pelvisU] += 0.036 * wave(2 * u + 0.33); p[.chestU] += 0.023 * wave(2 * u + 0.33)
            p[.headU] += 0.026 * wave(2 * u - 0.26); p[.headF] += 0.02 * wave(2 * u - 0.34); p[.headPitch] = 0.9 + 2.3 * wave(2 * u + 0.37)
            p[.tailTip] += 14 * wave(u + 0.42); p[.tailRoot] += 8.5 * wave(u + 0.09)
            return p
        case .run:
            var p = Pose(S, [
                .pelvisF: -0.47, .pelvisU: 0.73, .chestF: 0.32, .chestU: 0.755, .chestR: 0.40, .headF: 0.64, .headU: 1.17,
                .frontLeftL: 0.205, .frontRightL: -0.205, .hindLeftL: 0.215, .hindRightL: -0.215, .tailRoot: 156, .tailTip: 139, .tailLength: 1.23, .tailF: -0.36, .tailU: 0.04,
            ])
            // Both front legs reach out together while both hind legs push back.
            for (foot, delay) in [(Channel.frontLeftF, Float(0)), (.frontRightF, -0.05)] {
                p.values[foot.rawValue] = 0.515 + 0.47 * wave(u - delay - 0.377 + 0.25)
                p.values[foot.rawValue + 2] = max(0, 0.09 + 0.10 * wave(u - delay - 0.151 + 0.25))
            }
            for (foot, delay) in [(Channel.hindLeftF, Float(0)), (.hindRightF, 0.077)] {
                p.values[foot.rawValue] = -0.42 + 0.385 * wave(u - delay + 0.137 + 0.25)
                p.values[foot.rawValue + 2] = max(0, 0.03 + 0.24 * wave(u - delay + 0.32 + 0.25))
            }
            let reach = wave(u - 0.377 + 0.25)
            p[.chestF] += 0.053 * reach; p[.pelvisF] -= 0.07 * reach
            p[.pelvisU] += 0.063 * wave(u + 0.45); p[.headF] += 0.129 * wave(u - 0.10); p[.headU] += 0.097 * wave(u - 0.14); p[.headPitch] = 1.9 + 3.8 * wave(u - 0.12)
            p[.tailTip] += 9.7 * wave(u - 0.34); p[.tailRoot] += 9.3 * wave(u - 0.27); p[.shiftU] = 0.055 * wave(u + 0.18)
            return p
        case .sit:
            var p = Pose.sit
            p[.headU] += 0.012 * wave(u); p[.chestU] += 0.01 * wave(u); p[.tailCurl] += 14 * wave(u)
            return p
        case .loading:
            var p = Pose.sit
            p[.headRoll] += 5 * wave(u); p[.headU] += 0.015 * wave(2 * u); p[.tailCurl] += 14 * wave(u)
            return p
        case .lieDown:
            return Clip.keyed(u, [(0, Pose(S, [.headYaw: 10])), (0.32, .sit), (0.42, .sit), (0.64, .settle), (0.80, .loaf), (0.86, Pose(.loaf, [.eyes: 0.5])), (1, .sleep)])
        case .sleep:
            var p = Pose.sleep
            let breath = 0.5 + 0.5 * wave(u)
            p[.pelvisR] += 0.018 * breath; p[.chestR] += 0.012 * breath; p[.pelvisU] += 0.014 * breath; p[.headU] += 0.012 * breath
            return p
        case .wake:
            // Eyes open, a look around, up, a long stretch with the eyes shut, then two shakes of the head.
            return Clip.keyed(u, [
                (0, .sleep), (0.05, .sleep), (0.10, .loaf), (0.21, .loaf), (0.28, Pose(.settle, [.headF: 0.36, .headU: 0.82, .tailSide: 60, .tailCurl: 150])), (0.35, .crouch),
                (0.42, Pose(.crouch, [.pelvisU: 0.72, .tailRoot: 126, .tailTip: 100])),
                (0.49, Pose(.bow, [.eyes: 0, .tailRoot: 106, .tailTip: 34])), (0.60, Pose(.bow, [.eyes: 0, .headU: 0.76, .chestU: 0.51, .tailRoot: 100, .tailTip: 18])),
                (0.67, Pose(.bow, [.eyes: 0.55, .chestU: 0.60, .headU: 0.92, .tailRoot: 104, .tailTip: 30])),
                (0.73, Pose(S, [.eyes: 0.8])), (0.77, Pose(S, [.eyes: 0, .headRoll: 13, .headYaw: 6, .earSpread: 10])), (0.81, Pose(S, [.eyes: 0, .headRoll: -11, .headYaw: -8, .earSpread: 10])),
                (0.85, Pose(S, [.eyes: 0, .headRoll: 7])), (0.90, S), (1, S),
            ])
        case .left:
            return Clip.right.pose(at: u).mirrored
        case .right:
            return Clip.keyed(u, [
                (0, .mix(S, .raiseRight, 0.45)), (0.14, .mix(.liftBoth, .raiseRight, 0.8)), (0.24, .raiseRight), (0.30, .raiseRight), (0.37, .strikeRight), (0.44, .swatRight), (0.60, .swatRight), (1, S),
            ])
        case .both:
            return Clip.keyed(u, [
                (0, .mix(S, .liftBoth, 0.7)), (0.10, .liftBoth), (0.20, .raiseBoth), (0.30, .raiseBoth), (0.37, .reachBoth), (0.44, .bow), (0.62, .bow), (1, S),
            ])
        case .spin:
            func turned(_ p: Pose, _ yaw: Float, _ more: KeyValuePairs<Channel, Float> = [:]) -> Pose { Pose(Pose(p, more), [.yaw: p[.yaw] + yaw]) }
            // Four turns, slowing down, then a stagger, a fall and a moment on its back.
            if u < 0.38 {
                let t = u / 0.38, spin = 1 - pow(1 - t, 1.7)
                var p = turned(.mix(S, .dizzy, min(1, t * 2)), 1440 * spin, [.dizzy: t > 0.35 ? 1 : 0, .roll: 9 * wave(t * 4) * (1 - t)])
                let scramble = 0.12 * wave(u * 11)
                p[.frontLeftF] += scramble; p[.frontRightF] -= scramble; p[.hindLeftF] -= scramble; p[.hindRightF] += scramble
                return p
            }
            var p = Clip.keyed(u, [
                (0.38, turned(.dizzy, 1440)), (0.43, turned(.stagger, 1440)), (0.46, turned(.stagger, 1440)), (0.51, turned(.dizzy, 1440)), (0.565, turned(.tip, 1440)), (0.63, turned(.flat, 1440)), (0.87, turned(.flat, 1440)),
                (0.94, turned(.tip, 1440, [.roll: 24, .tailRoot: 150, .tailTip: 130])), (1, Pose(S, [.yaw: 1440])),
            ])
            if u > 0.63, u < 0.87 { let kick = 0.05 * wave(u * 16); p[.frontLeftF] += kick; p[.hindLeftF] -= kick; p[.tailCurl] += 12 * wave(u * 6) }
            p[.dizzy] = u > 0.965 ? 0 : 1
            if u > 0.965 { p[.eyes] = 0.1 }
            return p
        case .purr:
            let g = saturate((u - 0.09) / 0.685)
            var p = g > 0 && g < 1 ? Pose.mix(S, Clip.walk.pose(at: fract(u * 3)), min(0.6, g * 6, (1 - g) * 6)) : S
            p[.yaw] = 360 * g; p[.happy] = 1; p[.headU] += 0.05; p[.headPitch] = 6; p[.shiftL] = 0.012 * wave(u * 20); p[.tailTip] = 82 + 14 * wave(u * 2)
            return p
        case .stretch:
            var p = Clip.keyed(u, [(0, .bow), (0.42, Pose(.bow, [.pelvisU: 0.84, .chestU: 0.51, .headU: 0.76])), (0.50, Pose(.bow, [.eyes: 0.05, .pelvisU: 0.84])), (0.62, Pose(.bow, [.eyes: 0.05])), (0.70, .bow), (1, .bow)])
            p[.tailTip] += 20 * wave(u)
            return p
        case .meow:
            var p = Clip.keyed(u, [
                (0, S), (0.12, .meow), (0.30, Pose(.meow, [.mouth: 0.55])), (0.42, .meow), (0.68, Pose(.meow, [.mouth: 0.8])),
                (0.84, Pose(S, [.headPitch: 3, .happy: 1])), (1, S),
            ])
            p[.tailTip] += 8 * wave(u)
            p[.happy] = p[.mouth] > 0.12 ? 1 : 0
            return p
        case .roll:
            var p = Pose.ball
            p[.pitch] = 30 - 360 * u
            return p
        }
    }
}
