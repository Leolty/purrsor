import simd

/// The outline of a character's picture, worked out from its bones: enough to tell how far a point on the screen is from it.
///
/// Positions are in cat units from the feet, with y pointing down.
public struct Silhouette {
    /// A bar with round ends, and how high above the ground the middles of those ends are.
    private struct Bar { let a: Vec2, b: Vec2, ra: Float, rb: Float, za: Float, zb: Float }
    /// An ellipsoid as seen on the screen: its middle, and its three half axes.
    private struct Egg { let middle: Vec2, x: Vec2, y: Vec2, z: Vec2 }
    private var bars: [Bar] = [], eggs: [Egg] = []
    private let outline: Float
    /// Where on the screen "up from the ground" is.
    private let up: Vec2

    init(_ frame: CatFrame) {
        let build = frame.pet.build, s = Skeleton(frame.pose, build), view = Camera.basis(heading: frame.heading), p = frame.pose, hips = p[.pelvisR] * build.girth, chest = p[.chestR] * build.girth
        let isBall = p[.ball] > 0.5, ground = Camera.ground(Vec3(0, 0, 1)), middle = (hips + chest) / 2 + (isBall ? 0 : build.belly.y)
        func at(_ v: Vec3) -> Vec2 { let q = view * v; return Vec2(q.x, -q.y) }
        /// A ball rolls over the ground without being flattened by it.
        func bar(_ a: Vec3, _ b: Vec3, _ ra: Float, _ rb: Float) -> Bar {
            Bar(a: at(a), b: at(b), ra: ra, rb: rb, za: isBall ? 100 : simd_dot(view * a, ground), zb: isBall ? 100 : simd_dot(view * b, ground))
        }
        outline = frame.pet.look.outline
        up = Vec2(ground.x, -ground.y)
        bars = [bar(s.pelvis, s.mid, hips, middle), bar(s.mid, s.chest, middle, chest)]
        for l in s.legs {
            let joints = [l.hip, l.knee, l.foot, l.toe]
            for i in 0..<3 { bars.append(bar(joints[i], joints[i + 1], build.leg[i], build.leg[i + 1])) }
        }
        let last = Float(s.tail.count - 1)
        func thickness(_ i: Int) -> Float { lerp(build.tail.x, build.tail.y, pow(Float(i) / last, build.tail.z)) }
        for i in 1..<s.tail.count { bars.append(bar(s.tail[i - 1], s.tail[i], thickness(i - 1), thickness(i))) }
        for e in s.ears {
            // The sides of an ear are fuller than those of a cone, so it takes two bars.
            let root = s.head + s.headBasis * e.root, tip = s.head + s.headBasis * e.tip, half = lerp(build.earShape.x, build.earShape.y, pow(0.5, build.earShape.z))
            bars.append(bar(root, (root + tip) / 2, build.earShape.x, half))
            bars.append(bar((root + tip) / 2, tip, half, build.earShape.y))
        }
        func egg(_ offset: Vec3, _ r: Vec3) -> Egg {
            let b = s.headBasis
            return Egg(middle: at(s.head + b * offset), x: at(b[0] * r.x), y: at(b[1] * r.y), z: at(b[2] * r.z))
        }
        eggs = [egg(.zero, build.skull), egg(build.jawAt, build.jaw)]
    }

    /// How far a ball reaches from its middle, `z` above the ground, in a direction that climbs by `w`. What would be below the ground is cut off.
    private static func reach(_ r: Float, _ z: Float, _ w: Float) -> Float {
        if z + r * w >= 0 { return r }
        return (max(0, r * r - z * z) * max(0, 1 - w * w)).squareRoot() - z * w
    }

    /// Distance to the pale outline around the character. Negative inside.
    public func distance(to p: Vec2) -> Float {
        var d = Float.infinity
        for bar in bars {
            let pa = p - bar.a, ba = bar.b - bar.a, h = saturate(simd_dot(pa, ba) / (simd_dot(ba, ba) + 1e-6)), q = pa - ba * h, l = simd_length(q)
            d = min(d, l - Self.reach(lerp(bar.ra, bar.rb, h), lerp(bar.za, bar.zb, h), simd_dot(q, up) / max(l, 1e-5)))
        }
        for egg in eggs {
            let q = p - egg.middle, u = q / max(simd_length(q), 1e-5), reach = Vec3(simd_dot(egg.x, u), simd_dot(egg.y, u), simd_dot(egg.z, u))
            d = min(d, simd_length(q) - simd_length(reach))
        }
        return d - outline
    }

    /// How far the picture reaches in a direction, measured from the feet. `n` has a length of 1.
    public func reach(_ n: Vec2) -> Float {
        var most = -Float.infinity
        let climb = simd_dot(n, up)
        for bar in bars { most = max(most, simd_dot(bar.a, n) + Self.reach(bar.ra, bar.za, climb), simd_dot(bar.b, n) + Self.reach(bar.rb, bar.zb, climb)) }
        for egg in eggs { most = max(most, simd_dot(egg.middle, n) + simd_length(Vec3(simd_dot(egg.x, n), simd_dot(egg.y, n), simd_dot(egg.z, n)))) }
        return most + outline
    }
}

extension CatFrame {
    public var silhouette: Silhouette { Silhouette(self) }
}
