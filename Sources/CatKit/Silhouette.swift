import simd

/// The outline of a character's picture, worked out from its bones: enough to tell how far a point on the screen is from it.
///
/// Positions are in cat units from the feet, with y pointing down.
public struct Silhouette {
    /// A bar with round ends.
    private struct Bar { let a: Vec2, b: Vec2, ra: Float, rb: Float }
    /// An ellipsoid as seen on the screen: its middle, and its three half axes.
    private struct Egg { let middle: Vec2, x: Vec2, y: Vec2, z: Vec2 }
    private var bars: [Bar] = [], eggs: [Egg] = []
    private let outline: Float

    init(_ frame: CatFrame) {
        let s = Skeleton(frame.pose, frame.build), build = frame.build, view = Camera.basis(heading: frame.heading), p = frame.pose
        func at(_ v: Vec3) -> Vec2 { let q = view * v; return Vec2(q.x, -q.y) }
        outline = CatFrame.outline
        bars = [
            Bar(a: at(s.pelvis), b: at(s.mid), ra: p[.pelvisR], rb: (p[.pelvisR] + p[.chestR]) / 2 + build.belly.y),
            Bar(a: at(s.mid), b: at(s.chest), ra: (p[.pelvisR] + p[.chestR]) / 2 + build.belly.y, rb: p[.chestR]),
        ]
        for l in s.legs {
            let joints = [l.hip, l.knee, l.foot, l.toe].map(at)
            for i in 0..<3 { bars.append(Bar(a: joints[i], b: joints[i + 1], ra: build.leg[i], rb: build.leg[i + 1])) }
        }
        let tail = s.tail.map(at), last = Float(tail.count - 1)
        func thickness(_ i: Int) -> Float { lerp(build.tail.x, build.tail.y, pow(Float(i) / last, build.tail.z)) }
        for i in 1..<tail.count { bars.append(Bar(a: tail[i - 1], b: tail[i], ra: thickness(i - 1), rb: thickness(i))) }
        for e in s.ears {
            // The sides of an ear are fuller than those of a cone, so it takes two bars.
            let root = at(s.head + s.headBasis * e.root), tip = at(s.head + s.headBasis * e.tip), half = lerp(build.earShape.x, build.earShape.y, pow(0.5, build.earShape.z))
            bars.append(Bar(a: root, b: (root + tip) / 2, ra: build.earShape.x, rb: half))
            bars.append(Bar(a: (root + tip) / 2, b: tip, ra: half, rb: build.earShape.y))
        }
        func egg(_ offset: Vec3, _ r: Vec3) -> Egg {
            let b = s.headBasis
            return Egg(middle: at(s.head + b * offset), x: at(b[0] * r.x), y: at(b[1] * r.y), z: at(b[2] * r.z))
        }
        eggs = [egg(.zero, build.skull), egg(build.jawAt, build.jaw)]
    }

    /// Distance to the pale outline around the character. Negative inside.
    public func distance(to p: Vec2) -> Float {
        var d = Float.infinity
        for bar in bars {
            let pa = p - bar.a, ba = bar.b - bar.a, h = saturate(simd_dot(pa, ba) / (simd_dot(ba, ba) + 1e-6))
            d = min(d, simd_length(pa - ba * h) - lerp(bar.ra, bar.rb, h))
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
        for bar in bars { most = max(most, simd_dot(bar.a, n) + bar.ra, simd_dot(bar.b, n) + bar.rb) }
        for egg in eggs { most = max(most, simd_dot(egg.middle, n) + simd_length(Vec3(simd_dot(egg.x, n), simd_dot(egg.y, n), simd_dot(egg.z, n)))) }
        return most + outline
    }
}

extension CatFrame {
    /// Width of the pale outline around every character, in cat units.
    static let outline: Float = 0.075

    public var silhouette: Silhouette { Silhouette(self) }
}
