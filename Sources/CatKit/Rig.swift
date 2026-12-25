import Foundation
import simd

/// Joint positions for a pose, in cat space (forward, left, up).
public struct Skeleton {
    public struct Leg { public var hip, knee, foot, toe: Vec3 }

    public let pelvis, mid, chest, neck, head, headTop: Vec3
    public let headBasis: simd_float3x3
    public let bodyBasis: simd_float3x3
    /// Front left, front right, hind left, hind right.
    public let legs: [Leg]
    public let tail: [Vec3]
    /// In the head's own frame.
    public let ears: [(root: Vec3, tip: Vec3)]

    static let tailSegments = 12

    public init(_ p: Pose, _ build: Proportions = .standard) {
        let whole = rotation(yaw: p[.yaw], pitch: p[.pitch], roll: p[.roll])
        let pivot = Vec3(0, 0, p[.pivot]), shift = Vec3(p[.shiftF], p[.shiftL], p[.shiftU])
        let place = { (v: Vec3) -> Vec3 in whole * (v - pivot) + pivot + shift }

        let pel = Vec3(p[.pelvisF], p[.pelvisL], p[.pelvisU]), che = Vec3(p[.chestF], p[.chestL], p[.chestU]), hed = Vec3(p[.headF], p[.headL], p[.headU])
        let turn = rotation(yaw: p[.headYaw], pitch: p[.headPitch], roll: p[.headRoll])
        pelvis = place(pel)
        mid = place((pel + che) / 2 - Vec3(0, 0, p[.ball] > 0.5 ? 0 : build.belly.x))
        chest = place(che)
        neck = place((che + hed) / 2)
        head = place(hed)
        headTop = place(hed + turn * Vec3(0, 0, 0.5))
        headBasis = whole * turn

        // The body's own axes follow the spine, so markings stay in place when the back arches.
        let spine = chest - pelvis, length = simd_length(spine), left = whole * Vec3(0, 1, 0)
        let forward = length > 1e-5 ? spine / length : whole * Vec3(1, 0, 0)
        bodyBasis = simd_float3x3(forward, left, simd_cross(forward, left))

        func leg(_ channel: Channel, from root: Vec3, forward: Float, side s: Float, bend: Float) -> Leg {
            let side = s * build.limb.x, bone = build.limb.z
            let i = channel.rawValue, lift = p.values[i + 2], free = lift > 0.4 || lift < -0.1
            let hip = root + Vec3(forward, side, -build.limb.y), foot = Vec3(p.values[i], p.values[i + 1], lift + build.leg.z + 0.006)
            let half = simd_length(foot - hip) / 2, out = sqrt(max(0, bone * bone - half * half))
            let knee = (hip + foot) / 2 + Vec3(bend * 0.9, side > 0 ? 0.25 : -0.25, 0) * out
            let shin = foot - knee, along = free ? shin / max(1e-5, simd_length(shin)) : Vec3(1, 0, 0)
            return Leg(hip: place(hip), knee: place(knee), foot: place(foot), toe: place(foot + along * (free ? 0.04 : build.limb.w)))
        }
        legs = [
            leg(.frontLeftF, from: che, forward: 0, side: 1, bend: -1), leg(.frontRightF, from: che, forward: 0, side: -1, bend: -1),
            leg(.hindLeftF, from: pel, forward: -0.02, side: 1, bend: 1), leg(.hindRightF, from: pel, forward: -0.02, side: -1, bend: 1),
        ]

        var q = pel + Vec3(p[.tailF], 0, p[.tailU]), joints = [place(q)]
        for i in 0..<Skeleton.tailSegments {
            let t = Float(i) / Float(Skeleton.tailSegments - 1)
            let a = radians(lerp(p[.tailRoot], p[.tailTip], t)), b = radians(lerp(p[.tailSide], p[.tailCurl], t))
            q += Vec3(cos(a) * cos(b), sin(b), sin(a) * cos(b)) * (p[.tailLength] * build.tailLength / Float(Skeleton.tailSegments))
            joints.append(place(q))
        }
        tail = joints

        let e = radians(p[.earSpread])
        ears = [Float(1), -1].map { side in
            let root = build.earRoot, rise = build.earTip - root, mirror = Vec3(1, side, 1)
            return (root * mirror, (root + Vec3(rise.x - 0.42 * sin(e), rise.y + 0.30 * sin(e), rise.z * p[.earScale] * cos(e))) * mirror)
        }
    }
}

/// Orthographic view of the ground the cat walks on, as seen from slightly above.
public struct Camera {
    static let elevation: Float = 22
    static let ce = cos(radians(elevation)), se = sin(radians(elevation))

    /// Cat space to view space (right, up, towards the viewer). Heading 0 faces right, 90 faces the viewer, 180 faces left.
    public static func basis(heading: Float) -> simd_float3x3 {
        let c = cos(radians(heading)), s = sin(radians(heading))
        return simd_float3x3(Vec3(c, -s * se, s * ce), Vec3(s, c * se, -c * ce), Vec3(0, ce, se))
    }

    /// Ground space (x right, y towards the viewer, z up) to view space.
    static func ground(_ v: Vec3) -> Vec3 { Vec3(v.x, v.z * ce - v.y * se, v.y * ce + v.z * se) }
}
