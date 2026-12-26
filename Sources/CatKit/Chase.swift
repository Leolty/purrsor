import Foundation
import simd

/// The outline someone waits with. While they sit or lie down, it is something between two poses.
struct Stance {
    let from: Silhouette, to: Silhouette?, t: Float

    /// How far the feet have to be from a point in direction `d` for `margin` to be left between that point and the outline.
    func room(_ d: Vec2, _ margin: Float) -> Float {
        let d = simd_normalize(d), first = Berth.reach(from, d, margin)
        guard let to else { return first }
        return lerp(first, Berth.reach(to, d, margin), t)
    }

    /// The same, but the point does not get into a notch, such as the one between the head and the tail.
    func wideRoom(_ d: Vec2, _ margin: Float) -> Float {
        let c: Float = 0.94, s: Float = 0.34  // 20 degrees to either side
        let left = Vec2(c * d.x + s * d.y, c * d.y - s * d.x), right = Vec2(c * d.x - s * d.y, c * d.y + s * d.x)
        return max(room(d, margin), c * min(room(left, margin), room(right, margin)))
    }

    /// How far the picture reaches from the feet.
    func reach(_ n: Vec2) -> Float { max(from.reach(n), to?.reach(n) ?? 0) }
}

/// Where the cat stands: behind the pointer while that moves, where it arrived when that stops, and beside it after a quiet moment. Never on it, and always on the screen.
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
        /// Which way the cat looks.
        var heading: Float
        /// 1 when running.
        var stride: Float
        /// 0 just after the cat was busy with a trick, 1 when it is after the pointer again.
        var eagerness: Float
        /// Whether it is time to go to the usual place, or to stay there.
        var goesHome: Bool
        var feel: Feel
        /// The outline it has when it waits and looks in some direction.
        var stance: (_ heading: Float) -> Stance
        /// The corners of the screen, in points.
        var yard: (min: Vec2, max: Vec2)?

        /// The nearest place where the whole cat is on the screen.
        func inside(_ p: Vec2, _ stance: Stance, height: Float = 0) -> Vec2 {
            guard let yard else { return p }
            let left = Vec2(stance.reach(Vec2(-1, 0)), max(height, stance.reach(Vec2(0, -1)))), right = Vec2(stance.reach(Vec2(1, 0)), stance.reach(Vec2(0, 1)) - 0.05)
            let lo: Vec2 = (yard.min - pointer) / scale + left, hi: Vec2 = (yard.max - pointer) / scale - right
            return simd_clamp(p, lo, simd_max(lo, hi))
        }
    }

    /// Which way from the pointer the cat waits: to the side, a touch higher. In degrees, counted over the top.
    static let bearing: Float = 4
    /// How many seconds it runs behind a fast pointer at the very least.
    static let delay: Float = 0.05
    /// How many seconds it takes to get up to full speed.
    static let takeOff: Float = 0.15
    /// How hard it brakes at the end of a run, in points per second, per second.
    static let brakes: Float = 12000
    /// How many seconds pass before it notices that the pointer has set off.
    static let reaction: Float = 0.09
    /// How fast it strolls home, in cat units per second.
    static let stroll: Float = 3.2

    /// The jump that ends a pursuit. As soon as a fast pointer slows down, the cat ducks, jumps, lands beside it and only then brakes.
    struct Lunge {
        /// How many seconds it ducks, and how many it slides after it has landed.
        static let ducks: Float = 0.075, slides: Float = 0.18
        /// Seconds since it began.
        var age: Float = 0
        /// How long it is in the air.
        let flight: Float
        /// How high it jumps and how far it slides, in cat units.
        let height: Float
        var slide: Float
        /// How fast it was running, in points per second.
        let speed: Float

        /// From -1 to 0 while it ducks, to 1 while it is in the air, and to 2 while it slides.
        var progress: Float {
            if age < Lunge.ducks { return age / Lunge.ducks - 1 }
            let t = age - Lunge.ducks
            return t < flight ? t / flight : 1 + (t - flight) / Lunge.slides
        }
    }

    /// The pointer's speed with hardly any smoothing, to notice at once when it slows down.
    private struct Dash {
        private(set) var now: Float = 0
        var most: Float = 0
        private var silence: Float = 0

        /// Some mice report only every other frame, or less evenly than that. So a frame without a report means nothing, unless there are several of them.
        mutating func step(_ dt: Float, _ points: Float) {
            silence += dt
            if points > 0 {
                now += (points / silence - now) * (1 - exp(-silence * 30))
                silence = 0
            } else if silence > 0.035 {
                now *= exp(-dt * 45)
            }
            most = max(now, most * exp(-dt * 2))
        }
    }

    /// Where the cat should be now.
    private(set) var spot: Vec2
    /// Where it is going to wait.
    private(set) var home: Vec2
    /// 1 when it waits to the right of the pointer, -1 on the left.
    private(set) var side: Float = 1
    private var isRoofLow = false      // too close to the top of the screen to walk behind the pointer
    private var orbit: Float = 0       // how fast it is walking around the pointer
    private var pull: Float = 0        // 1 once it is in full pursuit, so that it takes off instead of being yanked along
    private var late: Float = 0        // how long it has been falling behind, up to its reaction time
    private var top: Float = 0         // how fast it has been running, in points per second
    private var peak: Float = 0        // how fast the pointer has been
    private var wasGoing = true
    private(set) var lunge: Lunge?
    private var dash = Dash()
    private var ahead: Float = 0       // how far a fast pointer gets, in points

    init(_ berth: Berth, _ now: Situation) {
        home = .zero
        spot = .zero
        findHome(berth, now)
        spot = home
    }

    /// 1 at home, 0 at one cat unit from there.
    var settled: Float { 1 - min(1, simd_distance(spot, home)) }

    /// The way it looks at home: at the pointer, but with its face to the viewer.
    var homeHeading: Float { side > 0 ? Cat.restHeading : 180 - Cat.restHeading }

    /// Stays where it is and lets the pointer go.
    mutating func stay(at p: Vec2) { spot = p; orbit = 0; pull = 0; late = 0; top = 0; peak = 0; wasGoing = false; lunge = nil; dash = Dash(); ahead = 0 }

    private static func bearing(_ d: Vec2) -> Float { degrees(atan2(-d.y, d.x)) }
    /// The direction at an angle that counts from the side where the cat waits.
    private func at(_ a: Float) -> Vec2 { Vec2(cos(radians(a)) * side, -sin(radians(a))) }

    /// Looks for a place to wait where the whole cat is on the screen.
    private mutating func findHome(_ berth: Berth, _ now: Situation) {
        var there = now.stance(homeHeading)
        let width: Float = (there.room(-at(Chase.bearing), now.margin) + berth.back) * now.scale
        func hasRoom(_ side: Float) -> Bool {
            guard let yard = now.yard else { return true }
            return side > 0 ? now.pointer.x + width <= yard.max.x : now.pointer.x - width >= yard.min.x
        }
        let before = side
        // On the side where it is anyway, as long as there is room. The right one is slightly favored.
        if !now.goesHome || !wasGoing { side = spot.x >= -0.35 ? 1 : -1 }
        if !hasRoom(side), hasRoom(-side) { side = -side }
        if side != before { there = now.stance(homeHeading) }

        func place(_ a: Float) -> Vec2 { at(a) * there.room(-at(a), now.margin) }
        guard let yard = now.yard else { home = place(Chase.bearing); return }
        // Close to the top of the screen it stands lower, just so low that its ears are still in the picture.
        let top = (yard.min.y - now.pointer.y) / now.scale + berth.height
        isRoofLow = top > -0.6 - (isRoofLow ? 0.3 : 0)
        var a = Chase.bearing
        if place(a).y < top {
            var low: Float = -90
            for _ in 0..<12 { let middle = (a + low) / 2; if place(middle).y < top { a = middle } else { low = middle } }
            a = low
        }
        var spot = place(a)
        // Right below the pointer it needs room for its ears when it sits up, too.
        spot.y = lerp(spot.y, max(spot.y, berth.height + now.margin), 1 - ramp(-85, -60, a))
        home = now.inside(spot, there, height: berth.height)
    }

    /// How far ahead a fast pointer gets, in points. As soon as it slows down, the cat sees its chance and closes in.
    private mutating func lead(_ dt: Float, _ now: Situation) -> Float {
        peak = max(now.pace, peak * exp(-dt * 2))
        let wanted = now.feel.lead(at: now.pace) * ramp(0.25, 0.72, now.pace / max(peak, 1))
        ahead += (wanted - ahead) * (1 - exp(-dt * (wanted > ahead ? 14 : 60)))  // the reports of a mouse are uneven, and this must not be
        return ahead
    }

    /// Whether this is the moment to jump: the pointer was fast, it is slowing down, and it is out of reach.
    func isTempted(_ now: Situation) -> Bool {
        guard lunge == nil, !now.goesHome, now.feel.chase > 0.15, pull > 0.3, dash.most > 500, dash.now < 0.7 * dash.most else { return false }
        return (simd_length(spot) - now.stance(now.heading).wideRoom(-spot, now.margin)) * now.scale > max(34, 0.9 * now.scale)
    }

    /// Begins a jump from where the cat is, at the speed it has.
    mutating func leap(from p: Vec2, speed: Float, _ now: Situation) {
        spot = p
        let away = max(0, simd_length(p) - now.stance(now.heading).wideRoom(-p, now.margin))
        lunge = Lunge(flight: clamp(away * now.scale / 1100, 0.12, 0.17), height: clamp(0.17 * away, 0.4, 0.95), slide: clamp(0.16 * away, 0.4, 1), speed: speed)
        dash.most = dash.now
        top = 0
    }

    /// One frame of that jump. Wherever the pointer goes meanwhile, it comes down beside it.
    private mutating func fly(_ dt: Float, _ here: Stance, _ now: Situation) {
        guard var l = lunge else { return }
        l.age += dt
        let u = l.progress, far = simd_length(spot), enough = here.wideRoom(-spot, now.margin), lands = enough + l.slide
        if u < 0 {
            // It stops short to gather its strength.
            spot *= max(min(far, lands), far - l.speed * (1 - 0.88 * ease(min(1, (u + 1) * 1.7))) * dt / now.scale) / far
        } else if u < 1 {
            let left = max(dt, Lunge.ducks + l.flight - l.age + dt), step = (lands / far - 1) * spot * (dt / left), most = 2800 * dt / now.scale
            spot += step * min(1, most / max(simd_length(step), 1e-4))
        } else {
            // It slides from wherever its feet came down, which is seldom exactly the right place.
            if l.age - dt < Lunge.ducks + l.flight { l.slide = clamp(far - enough, 0, l.slide + 1) }
            let slides = pow(1 - min(1, u - 1), 2) * l.slide
            // If the pointer is off again, so is the cat.
            if far > enough + slides + 0.3 { lunge = nil; pull = 1; return }
            spot *= (enough + slides) / far
        }
        lunge = u < 2 ? l : nil
    }

    /// Moves on by one frame, in which the pointer has moved by `moved` cat units.
    mutating func step(_ dt: Float, _ moved: Vec2, _ berth: Berth, _ now: Situation) {
        // It stays where it is while the pointer moves on ...
        spot -= moved
        dash.step(dt, simd_length(moved) * now.scale)
        if simd_length(spot) < 0.01 { spot = Vec2(0, -0.01) }
        findHome(berth, now)
        wasGoing = now.goesHome

        if lunge != nil {
            _ = lead(dt, now)
            let here = now.stance(now.heading)
            fly(dt, here, now)
            spot = now.inside(spot, here)
            return
        }

        let here = now.stance(now.heading), isSlow: Float = 1 - ramp(70, 300, now.pace)
        /// How far from the pointer the cat has to stand in direction `d` from there. On the move its legs need more room.
        let walks = orbit / Chase.stroll
        func room(_ d: Vec2) -> Float {
            let busy: Float = isSlow < 1 || walks > 0 ? berth.distance(-d, heading: now.heading, margin: now.margin, stride: now.stride) : 0
            guard isSlow > 0 else { return busy }
            let calm = here.wideRoom(-d, now.margin)
            return lerp(busy, walks > 0 ? lerp(calm, max(calm, busy), walks) : calm, isSlow)
        }
        let quick: Float = 10 * dt, step = simd_length(moved)  // the most a cat can dodge or catch up in this frame, and what the pointer moved
        let far = simd_length(spot)
        let isAtHome: Float = now.goesHome ? 1 - ramp(0.05, 0.4, simd_distance(spot, home)) : 0
        // At speed it leaves a little more room, because it cannot stop as suddenly as a hand.
        let enough: Float = lerp(room(spot), simd_length(home), isAtHome), extra: Float = max(0.012 * now.pace, Chase.delay * now.pace - enough * now.scale, lead(dt, now))
        let close: Float = enough + 0.012 * now.pace / now.scale, wanted: Float = enough + extra / now.scale
        // A cat that waits is never exactly where it should be. That must not count as a pursuit, or it would sometimes start with a jerk.
        // And nobody sets off in the same instant as the hand.
        let isBehind = far > close + 0.005
        late = isBehind ? min(Chase.reaction, late + dt) : max(0, late - dt * 0.5)
        pull = clamp(pull + (isBehind && late >= Chase.reaction * min(1, now.feel.chase) ? dt : -dt) / Chase.takeOff, 0, 1)
        if far > wanted, pull > 0 {
            // ... until it has fallen too far behind.
            let missing: Float = far - wanted, points: Float = missing * now.scale, arrives: Float = missing * (1 - exp(-dt * 25))
            // Once it is running, it keeps up its speed until it is close, and brakes at the last moment.
            let keepsUp: Float = step * ease(pull), pace: Float = keepsUp * now.scale / dt
            top = max(top * exp(-dt * 1.5), 350 + 8 * points)
            let sprint: Float = min(max(top - pace, 8 * points), (2 * Chase.brakes * points).squareRoot(), 25 * points) * ease(now.eagerness) * ease(pull)
            let closer: Float = max(wanted, far - keepsUp - max(min(quick, arrives), sprint * dt / now.scale))
            top = max(top, (far - closer) * now.scale / dt)
            spot *= closer / far
        } else if far > close, pull > 0, wanted > close {
            // The pointer is getting away. The cat sets off after it, slowly at first, and is as fast as it once it is as far behind as it should be.
            let away: Float = max(0, -simd_dot(moved, spot) / far), closer: Float = far - away * ease(pull) * (far - close) / (wanted - close)
            top = max(top, (far - closer) * now.scale / dt)
            spot *= closer / far
        } else {
            top *= exp(-dt * 8)
        }
        if far < enough, isAtHome < 1, isSlow > 0 {
            // It gets out of the way of a slow pointer, by the nearest side and rather behind it than in front. A fast one may run right through between its legs.
            func open(_ s: Vec2) -> Float { simd_length(s) / room(s) }
            let e = Vec2(0.02, 0), n = Vec2(0, 0.02)
            let across: Float = open(spot + e) - open(spot - e), along: Float = open(spot + n) - open(spot - n)
            let slope = Vec2(across, along) / 0.04 - Vec2(0, 0.25), steep: Float = max(simd_length(slope), 0.05)
            let hurry: Float = 1 - exp(-dt * 60 * isSlow), missing: Float = max(0, 1 - open(spot)) / steep
            spot += slope / steep * min(quick, missing * hurry)
        }
        if now.goesHome { stroll(dt, berth, now) } else { orbit = 0 }

        // It never leaves the screen, whatever the pointer does.
        spot = now.inside(spot, here)
    }

    /// Walks around the pointer to the usual place, without hurry: behind the pointer if it comes from the other side, straight up if it comes from below. Under a low roof it passes in front.
    private mutating func stroll(_ dt: Float, _ berth: Berth, _ now: Situation) {
        let mirror = Vec2(side, 1), goal = Chase.bearing(home * mirror), far = simd_length(spot)
        func room(_ d: Vec2) -> Float { berth.distance(-d, heading: homeHeading, margin: now.margin, stride: 0) }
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
        walk.step(to: 0, omega: 5, dt: dt)
        orbit = clamp(-walk.v, 0, min(Chase.stroll, orbit + 9 * dt))
        if first > 1e-4 { angle -= part * min(Float(parts), orbit * dt / first) }
        spot = at(angle) * far
        // The last few steps lead exactly home.
        let isBeside: Float = 1 - ramp(8, 40, abs(angle - goal)), settles: Float = 1 - exp(-dt * 7 * isBeside)
        spot += (home - spot) * settles
    }
}
