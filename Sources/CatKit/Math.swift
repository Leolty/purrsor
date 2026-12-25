import Foundation
import simd

public typealias Vec2 = SIMD2<Float>
public typealias Vec3 = SIMD3<Float>
public typealias Vec4 = SIMD4<Float>

@inlinable public func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inlinable public func lerp(_ a: Vec2, _ b: Vec2, _ t: Float) -> Vec2 { a + (b - a) * t }
@inlinable public func lerp(_ a: Vec3, _ b: Vec3, _ t: Float) -> Vec3 { a + (b - a) * t }
@inlinable public func clamp(_ x: Float, _ lo: Float, _ hi: Float) -> Float { min(hi, max(lo, x)) }
@inlinable public func saturate(_ x: Float) -> Float { clamp(x, 0, 1) }

/// Hermite ease between 0 and 1.
@inlinable public func ease(_ t: Float) -> Float { let x = saturate(t); return x * x * (3 - 2 * x) }

/// 0 below `a`, 1 above `b`, eased in between.
@inlinable public func ramp(_ a: Float, _ b: Float, _ x: Float) -> Float { ease((x - a) / (b - a)) }

/// Sine of a phase measured in turns.
@inlinable public func wave(_ turns: Float) -> Float { sin(turns * 2 * .pi) }

@inlinable public func fract(_ x: Float) -> Float { x - floor(x) }

/// Wraps an angle in degrees to -180..<180.
@inlinable public func wrapDegrees(_ a: Float) -> Float {
    let r = (a + 180).truncatingRemainder(dividingBy: 360)
    return (r < 0 ? r + 360 : r) - 180
}

@inlinable public func radians(_ degrees: Float) -> Float { degrees * .pi / 180 }
@inlinable public func degrees(_ radians: Float) -> Float { radians * 180 / .pi }

/// Rotation whose columns are the forward, left and up axes after yaw (to the left), pitch (nose up) and roll (left side up).
func rotation(yaw: Float, pitch: Float, roll: Float) -> simd_float3x3 {
    let (cy, sy) = (cos(radians(yaw)), sin(radians(yaw)))
    let (cp, sp) = (cos(radians(pitch)), sin(radians(pitch)))
    let (cr, sr) = (cos(radians(roll)), sin(radians(roll)))
    let z = simd_float3x3(Vec3(cy, sy, 0), Vec3(-sy, cy, 0), Vec3(0, 0, 1))
    let y = simd_float3x3(Vec3(cp, 0, sp), Vec3(0, 1, 0), Vec3(-sp, 0, cp))
    let x = simd_float3x3(Vec3(1, 0, 0), Vec3(0, cr, sr), Vec3(0, -sr, cr))
    return z * y * x
}

/// A spring that is exact for critical damping and sub-stepped otherwise, so it is stable at any frame rate.
public struct Spring: Equatable {
    public var x: Float
    public var v: Float

    public init(_ x: Float = 0, velocity: Float = 0) { self.x = x; self.v = velocity }

    /// - Parameters:
    ///   - omega: stiffness in radians per second. The spring covers most of the distance in about `4 / omega` seconds.
    ///   - zeta: damping ratio. 1 never overshoots.
    public mutating func step(to target: Float, omega: Float, zeta: Float = 1, dt: Float) {
        guard dt > 0 else { return }
        if zeta >= 0.999 {
            let d = x - target, k = (v + omega * d) * dt, e = exp(-omega * dt)
            x = target + (d + k) * e
            v = (v - omega * k) * e
        } else {
            let n = max(1, Int((dt * omega * 6).rounded(.up))), h = dt / Float(n)
            for _ in 0..<n {
                v += (-omega * omega * (x - target) - 2 * zeta * omega * v) * h
                x += v * h
            }
        }
    }

    /// Like `step`, but takes the short way round for angles in degrees.
    public mutating func stepAngle(to target: Float, omega: Float, zeta: Float = 1, dt: Float) {
        step(to: x + wrapDegrees(target - x), omega: omega, zeta: zeta, dt: dt)
        x = wrapDegrees(x)
    }

    public mutating func snap(to value: Float) { x = value; v = 0 }
}

/// Two springs side by side.
public struct Spring2 {
    public var x: Spring, y: Spring

    public init(_ p: Vec2 = .zero) { x = Spring(p.x); y = Spring(p.y) }

    public var position: Vec2 { get { Vec2(x.x, y.x) } set { x.x = newValue.x; y.x = newValue.y } }
    public var velocity: Vec2 { get { Vec2(x.v, y.v) } set { x.v = newValue.x; y.v = newValue.y } }

    public mutating func step(to t: Vec2, omega: Float, zeta: Float = 1, dt: Float) {
        x.step(to: t.x, omega: omega, zeta: zeta, dt: dt)
        y.step(to: t.y, omega: omega, zeta: zeta, dt: dt)
    }

    public mutating func snap(to p: Vec2) { x.snap(to: p.x); y.snap(to: p.y) }
}

/// Small seedable generator (SplitMix64), so animations can be replayed exactly in tests and recordings.
public struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    public mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }
    public mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
}
