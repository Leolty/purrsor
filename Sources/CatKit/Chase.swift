import Foundation
import simd

/// Where the cat stands: behind the pointer while that moves, beside it when it stops, never on it, and always on the screen.
///
/// Lengths are in cat units and positions are relative to the pointer, with y pointing down.
struct Chase {
    /// What it has to know about the present moment.
    struct Situation {
        var pointer: Vec2
        /// Points per cat unit.
        var scale: Float
        /// Free space there has to be around the middle of the pointer.
        var margin: Float
        /// The pointer's speed in points per second.
        var pace: Float
        /// 0 while the pointer moves quickly, 1 when it stands still or nearly so.
        var waits: Float
        /// 1 when running.
        var stride: Float
        /// 0 just after the cat was busy with a trick, 1 when it is after the pointer again.
        var chase: Float
        /// How far away the feet are to be when the cat waits in its present pose, and how far that pose reaches towards the pointer.
        var rest: Float, front: Float
        /// The corners of the screen, in points.
        var yard: (min: Vec2, max: Vec2)?

        /// The nearest place where the whole cat is on the screen.
        func inside(_ p: Vec2, _ berth: Berth) -> Vec2 {
            guard let yard else { return p }
            let lo: Vec2 = (yard.min - pointer) / scale + Vec2(front, berth.height), hi: Vec2 = (yard.max - pointer) / scale - Vec2(front, 0.1)
            return simd_clamp(p, lo, simd_max(lo, hi))
        }
    }

    /// Which way from the pointer the cat waits: to the right, a touch higher, as in the original. In degrees, counted over the top.
    static let bearing: Float = 4
    /// How many seconds it runs behind a fast pointer, as in the original.
    static let delay: Float = 0.05
    /// How many seconds it takes to get up to full speed.
    static let takeOff: Float = 0.15

    /// Where the cat should be now.
    private(set) var spot: Vec2
    /// Where it is going to wait.
    private(set) var home: Vec2
    /// 1 when it waits to the right of the pointer, -1 when there is no room for that.
    private(set) var side: Float = 1
    private var isRoofLow = false      // too close to the top of the screen to walk behind the pointer
    private var orbit: Float = 0       // how fast it is walking around the pointer
    private var pull: Float = 0        // 1 once it is in full pursuit, so that it takes off instead of being yanked along

    init(_ berth: Berth, _ now: Situation) {
        home = .zero
        spot = .zero
        findHome(berth, now)
        spot = home
    }

    /// 1 at home, 0 at one cat unit from there.
    var settled: Float { 1 - min(1, simd_distance(spot, home)) }

    /// Stays where it is and lets the pointer go.
    mutating func stay(at p: Vec2) { spot = p; orbit = 0; pull = 0 }

    private static func bearing(_ d: Vec2) -> Float { degrees(atan2(-d.y, d.x)) }
    /// The direction at an angle that counts from the side where the cat waits.
    private func at(_ a: Float) -> Vec2 { Vec2(cos(radians(a)) * side, -sin(radians(a))) }

    /// Looks for a place to wait where the whole cat is on the screen.
    private mutating func findHome(_ berth: Berth, _ now: Situation) {
        func place(_ a: Float) -> Vec2 {
            let free: Float = berth.distance(-at(a), margin: now.margin, waits: 1, stride: 0), isBeside: Float = 1 - ramp(8, 40, abs(a - Chase.bearing))
            return at(a) * lerp(free, now.rest, isBeside)
        }
        guard let yard = now.yard else { home = place(Chase.bearing); return }
        // To the right if there is room, and once on the left only back when there is plenty.
        let wide = now.rest + berth.back + (side > 0 ? 0 : 0.6)
        side = now.pointer.x + wide * now.scale <= yard.max.x || now.pointer.x - wide * now.scale < yard.min.x ? 1 : -1
        // Close to the top of the screen it stands lower, just so low that its ears are still in the picture.
        let top = (yard.min.y - now.pointer.y) / now.scale + berth.height
        isRoofLow = top > -0.6 - (isRoofLow ? 0.3 : 0)
        var a = Chase.bearing
        if place(a).y < top {
            var low: Float = -90
            for _ in 0..<12 { let middle = (a + low) / 2; if place(middle).y < top { a = middle } else { low = middle } }
            a = low
        }
        home = now.inside(place(a), berth)
    }

    /// Moves on by one frame, in which the pointer has moved by `moved` cat units.
    mutating func step(_ dt: Float, _ moved: Vec2, _ berth: Berth, _ now: Situation) {
        findHome(berth, now)
        let mirror = Vec2(side, 1), goal = Chase.bearing(home * mirror), waits = now.waits
        /// How far from the pointer the cat has to stand in direction `d` from there.
        func room(_ d: Vec2) -> Float {
            let free: Float = berth.distance(-d, margin: now.margin, waits: waits, stride: now.stride), off: Float = abs(wrapDegrees(Chase.bearing(d * mirror) - goal))
            let isBeside: Float = waits * (1 - ramp(8, 40, off))
            return lerp(free, simd_length(home), isBeside)
        }

        let quick: Float = 10 * dt, step = simd_length(moved)  // the most a cat can dodge or catch up in this frame, and what the pointer moved
        // It stays where it is while the pointer moves on ...
        spot -= moved
        if simd_length(spot) < 0.01 { spot = Vec2(0, -0.01) }
        var far = simd_length(spot)
        // At speed it leaves a little more room, because it cannot stop as suddenly as a hand.
        let enough: Float = room(spot), extra: Float = max(0.012 * now.pace, Chase.delay * now.pace - enough * now.scale)
        let wanted: Float = enough + extra / now.scale, isBehind = far > wanted
        pull = clamp(pull + (isBehind ? dt : -dt) / Chase.takeOff, 0, 1)
        if isBehind {
            // ... until it has fallen too far behind.
            let hurry: Float = 1 - exp(-dt * 12 * ease(now.chase)), sprint: Float = (far - wanted) * hurry
            let closer: Float = far - step * ease(pull) - max(quick, sprint)
            spot *= max(wanted, closer) / far
        } else {
            // It gets out of the way of a slow pointer, by the nearest side. A fast one may run right through between its legs.
            func open(_ s: Vec2) -> Float { simd_length(s) / room(s) }
            let e = Vec2(0.02, 0), n = Vec2(0, 0.02)
            let across: Float = open(spot + e) - open(spot - e), along: Float = open(spot + n) - open(spot - n)
            let slope = Vec2(across, along) / 0.04, steep: Float = max(simd_length(slope), 0.05)
            let hurry: Float = 1 - exp(-dt * 60 * waits), missing: Float = max(0, 1 - open(spot)) / steep
            spot += slope / steep * min(quick, missing * hurry)
        }

        // When the pointer stops, the cat walks around it to its usual place: behind the pointer if it comes from the other side, straight up if it comes from below. Under a low roof it passes in front.
        far = simd_length(spot)
        var angle = Chase.bearing(spot * mirror)
        if isRoofLow { if angle > 100 { angle -= 360 } } else if angle < -130 { angle += 360 }
        let parts = 24, part = (angle - goal) / Float(parts)
        var way: Float = 0, first: Float = 0, last = at(angle) * room(at(angle))
        for i in 1...parts {
            let d = at(angle - part * Float(i)), p = d * room(d)
            way += simd_distance(p, last)
            if i == 1 { first = way }
            last = p
        }
        var walk = Spring(way, velocity: -orbit)
        walk.step(to: 0, omega: 15, dt: dt)
        let isNear: Float = 1 - ramp(1.3, 2.5, far / room(spot))  // coming from far away, it runs straight to the pointer first
        orbit = clamp(-walk.v, 0, min(14, orbit + 130 * dt)) * waits * isNear
        if first > 1e-4 { angle -= part * min(Float(parts), orbit * dt / first) }
        spot = at(angle) * far
        // The last few steps lead exactly home.
        let isBeside: Float = 1 - ramp(8, 40, abs(angle - goal)), settles: Float = 1 - exp(-dt * 20 * waits * isBeside)
        spot += (home - spot) * settles

        // It never leaves the screen, whatever the pointer does.
        spot = now.inside(spot, berth)
    }
}
