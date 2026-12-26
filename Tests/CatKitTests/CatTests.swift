import simd
import Testing
@testable import CatKit

/// Runs a cat at a fixed frame rate with a pointer that moves along a path.
struct Walkthrough {
    var cat: Cat
    var time: Float = 0
    let rate: Float

    init(at p: Vec2 = Vec2(500, 500), rate: Float = 120) { cat = Cat(at: p); self.rate = rate }

    /// Steps for some seconds. `path` gives the pointer's position for the time since this call.
    mutating func run(_ seconds: Float, every: ((Cat) -> Void)? = nil, path: (Float) -> Vec2) {
        for i in 1...max(1, Int(seconds * rate)) {
            cat.step(1 / rate, pointer: path(Float(i) / rate))
            every?(cat)
        }
        time += seconds
    }

    mutating func wait(_ seconds: Float, at p: Vec2 = Vec2(500, 500), every: ((Cat) -> Void)? = nil) { run(seconds, every: every) { _ in p } }

    /// Moves the pointer from the middle in some direction, the way a hand does, and returns where it stops.
    mutating func flick(_ distance: Float, toward angle: Float, every: ((Cat) -> Void)? = nil) -> Vec2 {
        let a = radians(angle), start = Vec2(500, 500), end = start + Vec2(cos(a), sin(a)) * distance, time = 0.10 + 0.105 * log2(distance / 12 + 1)
        run(time, every: every) { let u = min(1, $0 / time); return lerp(start, end, u * u * u * (10 + u * (6 * u - 15))) }
        return end
    }
}

extension Cat {
    /// Points between the edge of the dot and the cat's outline. Negative when they touch.
    func gap(to p: Vec2) -> Float { frame.silhouette.distance(to: (p - position) / scale) * scale - pointerWidth }
    /// While its paw is down on what was clicked.
    var isStriking: Bool { (0.45...0.6).contains(time(of: .left, .right, .both)) }
    /// The gaps so far together with the one now.
    func touch(_ p: Vec2, _ before: ClosedRange<Float>?) -> ClosedRange<Float> { let g = gap(to: p); return min(g, before?.lowerBound ?? g)...max(g, before?.upperBound ?? g) }
    /// How far it is through one of these animations, or 0.
    func time(of clips: Clip...) -> Float { clips.contains(clip) ? progress : 0 }
    func covers(_ p: Vec2) -> Bool { frame.silhouette.distance(to: (p - position) / scale) < 0 }
    /// How far the picture sticks out of the screen, in points.
    func sticksOut(of yard: (min: Vec2, max: Vec2)) -> Float {
        let outline = frame.silhouette, lo = position - Vec2(outline.reach(Vec2(-1, 0)), outline.reach(Vec2(0, -1))) * scale, hi = position + Vec2(outline.reach(Vec2(1, 0)), outline.reach(Vec2(0, 1))) * scale
        return max(yard.min.x - lo.x, yard.min.y - lo.y, hi.x - yard.max.x, hi.y - yard.max.y)
    }
}

@Suite struct Following {
    @Test func theFasterThePointerTheFartherItGetsAway() {
        func behind(_ speed: Float, chase: Float = 1) -> Float {
            var w = Walkthrough()
            w.cat.feel.chase = chase
            w.run(1.5) { Vec2(500 - speed * $0, 500) }
            #expect(w.cat.clip == (speed < 340 ? .walk : .run) && abs(wrapDegrees(w.cat.heading - 180)) < 8, "\(speed): \(w.cat.clip) toward \(w.cat.heading)")
            return w.cat.gap(to: Vec2(500 - speed * 1.5, 500))
        }
        let gaps = ([120, 250, 600, 1200, 2400, 5000] as [Float]).map { behind($0) }
        #expect(gaps[0] < 14 && gaps[1] < 20, "a slow one is followed closely, but the gaps were \(gaps)")
        #expect(zip(gaps, gaps.dropFirst()).allSatisfy { $0 < $1 } && gaps[5] < 260, "nobody loses it out of sight: \(gaps)")
        #expect(behind(1600, chase: 0) < 50, "whoever prefers a cat close behind can have that")
    }

    @Test(arguments: [Float(0.5), 1, 2]) func catchesUpSoonAfterAStop(size: Float) {
        for distance in [60, 150, 300, 600, 900] as [Float] {
            for k in 0..<8 {
                var w = Walkthrough()
                w.cat.size = size
                w.wait(0.5)
                let end = w.flick(distance, toward: Float(k) * 45)
                w.wait(0.4, at: end)
                #expect(w.cat.gap(to: end) / size.squareRoot() < Cat.gap + 5, "still \(w.cat.gap(to: end)) points away, \(distance) points toward \(k * 45) degrees")
            }
        }
    }

    @Test func runningDependsOnTheHandAndNotOnTheCat() {
        for speed in [200, 300, 500, 900] as [Float] {
            let clips = [Float(0.5), 1, 2].map { size in
                var w = Walkthrough()
                w.cat.size = size
                w.run(1.5) { Vec2(500 + speed * $0, 500) }
                return w.cat.clip
            }
            #expect(clips == Array(repeating: speed < 400 ? .walk : .run, count: 3), "\(speed) points per second: \(clips)")
        }
    }

    @Test func movesItsLegsFasterTheFasterItGoes() {
        func strides(_ speed: Float) -> Float {
            var w = Walkthrough(), turns: Float = 0, last: Float = 0
            w.run(1) { Vec2(500 - speed * $0, 500) }
            last = w.cat.progress
            w.run(2, every: { turns += fract($0.progress - last); last = $0.progress }) { Vec2(500 - speed * (1 + $0), 500) }
            return turns / 2
        }
        let walks = ([60, 150, 300] as [Float]).map(strides), runs = ([500, 1200, 2500] as [Float]).map(strides)
        #expect(zip(walks, walks.dropFirst()).allSatisfy { $0 * 1.15 < $1 } && zip(runs, runs.dropFirst()).allSatisfy { $0 * 1.15 < $1 }, "strides per second: \(walks), \(runs)")
    }

    @Test func digsItsPawsInAtTheEndOfARun() {
        func lowest(_ distance: Float) -> Float {
            var w = Walkthrough(), least: Float = 1
            w.wait(0.5)
            let end = w.flick(distance, toward: 180)
            w.wait(0.3, at: end) { least = min(least, $0.frame.pose[.pelvisU]) }
            w.wait(0.3, at: end)
            #expect(abs(w.cat.frame.pose[.pelvisU] - Pose.stand[.pelvisU]) < 0.03, "and then it stands")
            return least
        }
        #expect(lowest(600) < 0.62)
        #expect(lowest(30) > 0.70, "but not after a few steps")
    }

    @Test(arguments: [Float(0.5), 1, 2]) func keepsOffAMovingPointer(size: Float) {
        var covered: [String] = []
        for speed in [60, 120, 200, 500, 900, 1600] as [Float] {
            for k in 0..<16 {
                var w = Walkthrough()
                w.cat.size = size
                w.wait(1)
                let a = Float(k) * .pi / 8, dir = Vec2(cos(a), sin(a))
                w.run(1.2) { Vec2(500, 500) + dir * speed * $0 }
                if w.cat.covers(Vec2(500, 500) + dir * speed * 1.2) { covered.append("\(speed) points/s toward \(Float(k) * 22.5) degrees") }
            }
        }
        #expect(covered.count <= 1, "of 96: \(covered)")
    }

    @Test(arguments: [Float(0.5), 1, 2]) func leavesThePointerInViewWhenItStops(size: Float) {
        var covered = 0, all = 0
        for distance in [30, 60, 90, 150, 300, 600] as [Float] {
            for k in 0..<24 {
                var w = Walkthrough()
                w.cat.size = size
                w.wait(1)
                let end = w.flick(distance, toward: Float(k) * 15)
                w.wait(0.15, at: end)
                all += 1
                if w.cat.covers(end) { covered += 1 }
                w.wait(0.35, at: end)
                let more = w.cat.gap(to: end) / size.squareRoot() - Cat.gap
                #expect(more > -1 && more < 4, "the usual gap soon after, but it was \(w.cat.gap(to: end)) points at \(k * 15) degrees")
            }
        }
        #expect(covered * 30 <= all, "\(covered) of \(all)")
    }

    @Test func staysWhereItArrivesAndThenShowsItsFace() {
        // Running there and straight on to the usual place would be a lot of turning for nothing. But nobody wants to look at its back for long either.
        for k in 0..<24 {
            var w = Walkthrough()
            w.wait(0.5)
            let end = w.flick(300, toward: Float(k) * 15)
            w.wait(0.35, at: end)
            let place = w.cat.position, heading = w.cat.heading
            #expect(abs(wrapDegrees(heading - Float(k) * 15)) < 40, "it still looks the way it ran")
            w.wait(0.2, at: end)
            #expect(simd_distance(w.cat.position, place) < 5 && abs(wrapDegrees(w.cat.heading - heading)) < 8, "\(k * 15) degrees")
            w.wait(0.4, at: end)
            #expect([45, 135].contains { abs(wrapDegrees(w.cat.heading - $0)) < 15 }, "it looks toward \(w.cat.heading) after a move toward \(k * 15) degrees")
        }
    }

    @Test func turnsRoundWhenItIsAskedTo() {
        for moment in [Float(0.3), 1.2] {
            var w = Walkthrough()
            w.cat.feel.turn = moment
            w.wait(0.5)
            let end = w.flick(300, toward: -90)
            w.wait(moment - 0.05, at: end)
            #expect(sin(radians(w.cat.heading)) < -0.5, "its back is still turned")
            w.wait(0.45, at: end)
            #expect(sin(radians(w.cat.heading)) > 0.5, "now it shows its face")
        }
    }

    @Test func aNudgeDoesNotTurnItAround() {
        for distance in [8, 16, 30] as [Float] {
            for k in 0..<24 {
                var w = Walkthrough(), most: Float = 0
                w.wait(0.5)
                let watch: (Cat) -> Void = { most = max(most, abs(wrapDegrees($0.heading - Cat.restHeading))) }
                let end = w.flick(distance, toward: Float(k) * 15, every: watch)
                w.wait(3, at: end, every: watch)
                #expect(most < 60, "turned by \(most) degrees when the pointer moved \(distance) points toward \(k * 15) degrees")
            }
        }
    }

    @Test(arguments: [Cat.Paw.left, .right, .both]) func pouncesForwardFromWhereItIs(paw: Cat.Paw) {
        // Flick the mouse and click at once: it has to go on the way it is heading, not circle around to the usual side first.
        for k in 0..<24 {
            for pause in [Float(0.03), 0.12, 0.5] {
                var w = Walkthrough(), touch: ClosedRange<Float>?, closest = Float.infinity, turned: Float = 0
                w.cat.feel.turn = 2
                w.wait(0.5)
                let end = w.flick(300, toward: Float(k) * 15)
                w.wait(pause, at: end)
                w.cat.handle(.press(paw))
                w.cat.handle(.release)
                w.wait(0.4, at: end) { cat in
                    let paws = cat.frame.landmarks, hits = paw == .left ? paws.frontLeft : paw == .right ? paws.frontRight : (paws.frontLeft + paws.frontRight) / 2
                    if cat.isStriking { touch = cat.touch(end, touch); closest = min(closest, simd_distance(cat.position + hits * cat.scale, end)) }
                    if cat.time(of: .left, .right, .both) > 0.2 { turned = max(turned, abs(wrapDegrees(cat.heading - Float(k) * 15))) }
                }
                #expect(touch.map { $0.lowerBound > (pause < 0.3 ? -18 : -10) && $0.lowerBound < (paw == .both ? 5 : 1) } ?? false, "it touches the edge of the mark without going far below it, but \(touch.debugDescription) at \(k * 15) degrees after \(pause) s")
                if pause > 0.1 { #expect(closest > w.cat.pointerWidth && closest < w.cat.pointerWidth + 12, "with a paw that stays visible, but its middle is \(closest) points away at \(k * 15) degrees") }
                #expect(turned < 45, "it looked \(turned) degrees away from where it was going, \(k * 15) degrees")
                w.wait(0.35, at: end)
                #expect(w.cat.gap(to: end) > Cat.gap - 1.5, "and steps back again, but \(w.cat.gap(to: end)) at \(k * 15) degrees")
            }
        }
    }

    @Test func strollsHomeWithoutHurry() {
        for k in 0..<24 {
            var w = Walkthrough()
            w.wait(0.5)
            let end = w.flick(300, toward: Float(k) * 15)
            w.wait(w.cat.feel.turn + Cat.lingers, at: end)
            var last = w.cat, fastest: Float = 0, turning: Float = 0, closest = Float.infinity
            w.wait(3.4, at: end) { cat in
                fastest = max(fastest, simd_distance(cat.position, last.position) * 120)
                turning = max(turning, abs(wrapDegrees(cat.heading - last.heading)) * 120)
                closest = min(closest, cat.gap(to: end))
                last = cat
            }
            #expect(fastest < 200, "\(fastest) points per second from \(k * 15) degrees")
            #expect(turning < 330, "\(turning) degrees per second from \(k * 15) degrees")
            #expect(closest > -2, "\(closest) points from the dot on the way, from \(k * 15) degrees")
            #expect([45, 135].contains { abs(wrapDegrees(w.cat.heading - $0)) < 2 } && abs(w.cat.position.y - end.y) < 5, "beside the pointer, with its face to the viewer")
        }
    }

    @Test(arguments: [Float(0.5), 1, 2], [false, true]) func theGapIsTheSameInEveryPose(size: Float, onTheLeft: Bool) {
        // What people see is the space between the dot and the cat's outline, not where its feet are.
        var w = Walkthrough(), gaps: [Clip: Float] = [:]
        w.cat.size = size
        if onTheLeft { w.cat.yard = (Vec2(0, 0), Vec2(510, 900)) }
        for (seconds, clip) in [(Float(2.5), Clip.idle), (2.2, .sit), (6, .sleep)] {
            w.wait(seconds)
            #expect(w.cat.clip == clip)
            gaps[clip] = w.cat.gap(to: Vec2(500, 500))
        }
        #expect((w.cat.position.x < 500) == onTheLeft)
        for (clip, gap) in gaps { #expect(abs(gap - Cat.gap * size.squareRoot()) < 0.9, "\(clip): \(gap) points") }
    }

    @Test(arguments: [Float(0.5), 1, 2]) func makesRoomForAWiderPointer(size: Float) {
        // Over a link the dot gets a ring, and at the edge of a window it becomes an arrow. The gap stays the same.
        var w = Walkthrough()
        w.cat.size = size
        w.wait(1)
        for width in [Float(7.7), 14, Float(Laser().width(picture: 0))] {
            w.cat.pointerWidth = width
            w.wait(0.8)
            #expect(abs(w.cat.gap(to: Vec2(500, 500)) - Cat.gap * size.squareRoot()) < 0.9, "\(w.cat.gap(to: Vec2(500, 500))) points next to \(width)")
        }
    }

    @Test(arguments: [Float(0.5), 1, 2]) func theWholeCatStaysOnTheScreen(size: Float) {
        let yard = (min: Vec2(0, 0), max: Vec2(1440, 900))
        for place in [Vec2(700, 8), Vec2(700, 60), Vec2(1439, 450), Vec2(1400, 450), Vec2(1, 450), Vec2(700, 899), Vec2(1439, 1), Vec2(1, 1), Vec2(1439, 899), Vec2(1, 899)] {
            var w = Walkthrough(at: Vec2(700, 450)), out: Float = 0
            w.cat.size = size
            w.cat.yard = yard
            w.wait(0.5, at: Vec2(700, 450))
            w.run(0.6, every: { out = max(out, $0.position.y - yard.max.y, yard.min.y - $0.position.y, $0.position.x - yard.max.x, yard.min.x - $0.position.x) }) { lerp(Vec2(700, 450), place, ease($0 / 0.6)) }
            for moment in [Float(0.5), 3] {
                w.wait(moment, at: place)
                #expect(out < 1, "runs off the screen on its way to \(place)")
                #expect(w.cat.sticksOut(of: yard) < 0.2 * w.cat.scale, "\(w.cat.sticksOut(of: yard) / w.cat.scale) units at \(place) after \(moment) s")
                #expect(w.cat.gap(to: place) > Cat.gap * size.squareRoot() - 2, "\(w.cat.gap(to: place)) points at \(place) after \(moment) s")
            }
            #expect([45, 135].contains { abs(wrapDegrees(w.cat.heading - $0)) < 6 }, "in the end it shows its face, but at \(place) it looks toward \(w.cat.heading), \((w.cat.position - place) / w.cat.scale) units away")
        }
    }

    @Test func doesNotPaceBackAndForthNearTheEdge() {
        // Somewhere there is a point from which it changes sides. A hand that trembles there must not make it walk.
        var w = Walkthrough(at: Vec2(1200, 450)), changes = 0, isLeft = false
        w.cat.yard = (Vec2(0, 0), Vec2(1440, 900))
        w.run(4) { t in Vec2(1300 + 25 * t + 4 * wave(t * 3), 450) }
        for x in stride(from: Float(1330), to: 1439, by: 3) {
            for k in 0..<30 {
                w.wait(1 / 120, at: Vec2(x + (k % 2 == 0 ? 2 : -2), 450))
                let left = w.cat.position.x < x
                if left != isLeft { changes += 1; isLeft = left }
            }
        }
        #expect(changes <= 1, "\(changes) times")
        #expect(isLeft)
    }

    @Test func startsAndStopsWithoutAJerk() {
        // It may get going quickly, but gradually: what the eye notices is a sudden change of acceleration.
        // At several thousand points per second, as in the longest of these, it takes more to be noticed. A jump is a kick, and nothing else may be one.
        for distance in [30, 90, 300, 900] as [Float] {
            for k in 0..<24 {
                var w = Walkthrough(), last = w.cat.position, speed = Vec2.zero, push = Vec2.zero, worst: Float = 0
                let watch: (Cat) -> Void = { let now = ($0.position - last) * 120; worst = max(worst, $0.chase.lunge == nil ? simd_distance(now - speed, push) : 0); push = now - speed; speed = now; last = $0.position }
                let end = w.flick(distance, toward: Float(k) * 15, every: watch)
                w.wait(3, at: end, every: watch)
                #expect(worst < (distance > 600 ? 180 : 100), "a jolt of \(worst) points/s, \(distance) points toward \(k * 15) degrees")
            }
        }
    }

    /// When it ducked, was in the air and slid, in seconds since the pointer stopped, and how high it got.
    private func jump(_ distance: Float, toward angle: Float, chase: Float = 1, size: Float = 1, calm: Bool = false) -> (air: Float, slide: Float, distance: Float, height: Float, sank: Float)? {
        var w = Walkthrough(), air: Float = 0, slide: Float = 0, takeOff: Vec2?, landing = Vec2.zero, height: Float = 0, sank: Float = 0
        w.cat.size = size; w.cat.feel.chase = chase; w.cat.calm = calm
        w.wait(0.5)
        let stands = w.cat.frame.pose[.chestU]
        let watch: (Cat) -> Void = { cat in
            guard let l = cat.chase.lunge else { return }
            if l.progress < 0 { sank = max(sank, stands - cat.frame.pose[.chestU]) }
            if l.progress >= 0, l.progress < 1 { air += 1 / 120; takeOff = takeOff ?? cat.position; landing = cat.position; height = max(height, cat.frame.pose[.shiftU]) }
            if l.progress >= 1 { slide += 1 / 120 }
        }
        let end = w.flick(distance, toward: angle, every: watch)
        w.wait(1, at: end, every: watch)
        return takeOff.map { (air, slide, simd_distance($0, landing), height, sank) }
    }

    @Test(arguments: [Float(0.5), 1, 2]) func ducksJumpsAndOnlyThenBrakes(size: Float) {
        for k in 0..<16 {
            for distance in [350, 700] as [Float] {
                guard let j = jump(distance, toward: Float(k) * 22.5, size: size) else { Issue.record("no jump after \(distance) points toward \(Float(k) * 22.5) degrees"); continue }
                #expect(j.sank > 0.1, "it ducks first, but only by \(j.sank)")
                #expect(j.air > 0.1 && j.air < 0.2 && j.height > 0.3, "\(j.air) s in the air, \(j.height) high")
                #expect(j.distance > 25, "it jumps \(j.distance) points")
                #expect(j.slide > 0.1, "and slides for \(j.slide) s")
            }
        }
    }

    @Test func doesNotJumpAtEverything() {
        for k in 0..<8 {
            let angle = Float(k) * 45
            for distance in [15, 60, 110] as [Float] { #expect(jump(distance, toward: angle) == nil, "a short way is walked, \(distance) points toward \(angle)") }
            #expect(jump(700, toward: angle, chase: 0) == nil, "not for whoever wants it close behind")
            #expect(jump(700, toward: angle, calm: true) == nil, "not with reduced motion")
        }
    }

    @Test func survivesAPointerOnItsFeet() {
        // Straight through the middle of the cat, in steps that hit its feet exactly.
        let feet = Cat(at: .zero).position
        for step in [feet, feet - Vec2(0.8, 0), Vec2(0.01, 0), .zero] {
            var cat = Cat(at: .zero)
            for i in 1...240 { cat.step(1 / 120, pointer: step * Float(min(i, 2))) }
            #expect(cat.position.x.isFinite && cat.position.y.isFinite && cat.heading.isFinite)
        }
    }

    @Test func pawEndsUpNextToThePointer() {
        for start in [Vec2(200, 200), Vec2(900, 300), Vec2(500, 900)] {
            var w = Walkthrough(at: start)
            w.run(0.4) { lerp(start, Vec2(500, 500), $0 / 0.4) }
            w.wait(2.9)
            #expect(abs(w.cat.gap(to: Vec2(500, 500)) - Cat.gap) < 0.5)
            // To the right, unless it came from the left.
            #expect((w.cat.position.x > 500) == (start.x >= 500) && abs(w.cat.position.y - 500) < 5)
            #expect(abs(wrapDegrees(w.cat.heading - (start.x >= 500 ? 135 : 45))) < 3)
            #expect(w.cat.dot < 0.02)
        }
    }

    @Test func movementIsSmooth() {
        // A display draws 120 times a second, but a mouse may report 60, 125 or 1000 times: some frames get no report and some get two.
        for speed in [500, 1100, 3500] as [Float] {
            for reports in [60, 90, 125, 1000] as [Float] {
                var w = Walkthrough(), last = w.cat.position, steps: [Float] = []
                w.run(1.2, every: { steps.append(simd_distance($0.position, last)); last = $0.position; #expect($0.chase.lunge == nil, "nothing slowed down, so there is no reason to jump") }) { t in Vec2(500 + speed * (floor(t * reports) / reports), 500) }
                let cruise = steps.suffix(60)
                #expect(cruise.max()! / cruise.min()! < (reports > 60 ? 1.3 : 1.45), "steps between frames should be even: \(cruise.min()!)...\(cruise.max()!), \(speed) points a second with \(reports) reports")
            }
        }
    }

    @Test func sameResultAtAnyFrameRate() {
        var ends: [Vec2] = []
        for rate in [30, 60, 120, 240] as [Float] {
            var w = Walkthrough(rate: rate)
            w.run(0.5) { Vec2(500 + 800 * $0, 500 - 300 * $0) }
            ends.append(w.cat.position)
        }
        for e in ends { #expect(simd_distance(e, ends[2]) < 30) }
    }

    @Test func survivesLongPausesAndJumps() {
        var w = Walkthrough()
        w.cat.step(30, pointer: Vec2(5000, -4000))
        w.cat.step(0, pointer: Vec2(0, 0))
        w.wait(2, at: Vec2(-3000, 200))
        #expect(w.cat.position.x.isFinite && w.cat.position.y.isFinite)
        #expect(simd_distance(w.cat.position, Vec2(-3000, 200)) < 60)
    }

    @Test func poseNeverJumps() {
        // Mixes everything a hand can do and checks that no part of the cat moves too far between two frames.
        var w = Walkthrough(), random = SeededRandom(seed: 7), last = w.cat.frame.pose, worst: Float = 0, part = ""
        let lengths: [Channel] = [.pelvisF, .pelvisU, .chestF, .chestU, .headF, .headU, .frontLeftF, .frontLeftU, .frontRightF, .frontRightU, .hindLeftF, .hindRightF, .tailF]
        var p = Vec2(500, 500), v = Vec2.zero
        for _ in 0..<6000 {
            if random.unit() < 0.01 { v = random.unit() < 0.4 ? .zero : Vec2(random.range(-1500, 1500), random.range(-900, 900)) }
            if random.unit() < 0.006 { w.cat.handle([.press(.left), .press(.right), .press(.both), .scroll, .volume, .release, .shake(hard: true), .shake(hard: false)].randomElement(using: &random)!) }
            p += v / 120
            w.cat.step(1 / 120, pointer: p)
            let now = w.cat.frame.pose
            for c in lengths where abs(now[c] - last[c]) > worst { worst = abs(now[c] - last[c]); part = "\(c) in \(w.cat.clip) at \(w.cat.progress), holding \(w.cat.isHolding)" }
            last = now
        }
        #expect(worst < 0.34, "largest move between two frames at 120 Hz: \(worst) units, \(part)")
    }
}

@Suite struct Reactions {
    @Test func swatsWithTheRightPaw() {
        for (paw, clip) in [(Cat.Paw.left, Clip.left), (.right, .right), (.both, .both)] {
            var w = Walkthrough()
            w.wait(0.5)
            w.cat.handle(.press(paw))
            w.cat.handle(.release)
            #expect(w.cat.clip == clip)
            w.wait(0.6)
            #expect(w.cat.clip == .idle)
        }
    }

    @Test(arguments: [Float(0.5), 1, 2]) func holdsOnToWhatIsDragged(size: Float) {
        for speed in [40, 200, 700, 2000] as [Float] {
            for k in 0..<16 {
                var w = Walkthrough()
                w.cat.size = size
                w.wait(0.5)
                let a = Float(k) * .pi / 8, dir = Vec2(cos(a), sin(a))
                func at(_ t: Float) -> Vec2 { Vec2(500, 500) + dir * speed * t }
                w.cat.handle(.press(.left))
                w.run(0.5) { at($0) }
                #expect(w.cat.isDragging && w.cat.isHolding && w.cat.clip == .stretch)
                w.run(0.7) { at(0.5 + $0) }
                let paws = w.cat.frame.landmarks, middle = w.cat.position + (paws.frontLeft + paws.frontRight) / 2 * w.cat.scale
                // They hold it by its edge, or between them when it hangs above.
                #expect(simd_distance(middle, at(1.2)) < 0.2 * w.cat.scale + w.cat.pointerWidth, "its paws are \(simd_distance(middle, at(1.2)) / w.cat.scale) units from what it holds, at \(speed) points per second toward \(Float(k) * 22.5) degrees")
                if speed > 100 { #expect(abs(wrapDegrees(w.cat.heading - Float(k) * 22.5)) < 30, "and it comes after them, but looks toward \(w.cat.heading) at \(speed) toward \(Float(k) * 22.5)") }
                w.cat.handle(.release)
                w.wait(0.5, at: at(1.2))
                #expect(!w.cat.isDragging && !w.cat.isHolding && w.cat.clip != .stretch)
                #expect(w.cat.gap(to: at(1.2)) > Cat.gap * size.squareRoot() - 2, "it lets go and steps back, but only \(w.cat.gap(to: at(1.2))) points toward \(Float(k) * 22.5) degrees")
            }
        }
    }

    @Test func getsLongerTheFasterItIsPulled() {
        func length(_ speed: Float, stretch: Float = 1) -> Float {
            var w = Walkthrough()
            w.cat.feel.stretch = stretch
            w.wait(0.5)
            w.cat.handle(.press(.left))
            w.run(1.2) { Vec2(500 + speed * $0, 500) }
            let p = w.cat.frame.pose
            return p[.frontLeftF] - p[.pelvisF]
        }
        let lengths = ([100, 400, 1500] as [Float]).map { length($0) }
        #expect(lengths[0] + 0.1 < lengths[1] && lengths[1] + 0.1 < lengths[2], "\(lengths)")
        #expect(abs(length(1500, stretch: 0) - length(60, stretch: 0)) < 0.05 && length(1500, stretch: 2) > lengths[2] + 0.3)
    }

    @Test func staysOffTheWordsThatAreBeingSelected() {
        var w = Walkthrough()
        w.cat.isOverText = true
        w.wait(0.5)
        w.cat.handle(.press(.left))
        w.run(1.2, every: { #expect(!$0.isHolding) }) { Vec2(500 + 200 * $0, 500) }
        #expect(w.cat.isDragging && w.cat.clip == .walk && w.cat.gap(to: Vec2(740, 500)) > 4)
    }

    @Test func keepsHoldingOnWhateverElseHappens() {
        var w = Walkthrough()
        w.wait(0.5)
        w.cat.handle(.press(.left))
        w.run(0.4) { Vec2(500 + 300 * $0, 500) }
        for event in [Cat.Event.scroll, .press(.right), .volume, .loading(true)] {
            w.cat.handle(event)
            w.wait(0.1, at: Vec2(620, 500))
            #expect(w.cat.isHolding)
        }
        #expect(w.cat.frame.pose[.mouth] > 0.2, "it can meow at the same time")
        w.cat.handle(.shake(hard: true))
        w.wait(0.5, at: Vec2(620, 500))
        #expect(!w.cat.isHolding && w.cat.clip == .spin)
    }

    @Test func coversTheMarkIfItMay() {
        for k in 0..<12 {
            var w = Walkthrough(), closest = Float.infinity
            w.cat.keepsMarkInView = false
            w.wait(0.5)
            let end = w.flick(300, toward: Float(k) * 30)
            w.wait(0.4, at: end)
            w.cat.handle(.press(.left))
            w.cat.handle(.release)
            w.wait(0.4, at: end) { if $0.isStriking { closest = min(closest, simd_distance($0.position + $0.frame.landmarks.frontLeft * $0.scale, end)) } }
            #expect(closest < 5, "the paw lands on it, but \(closest) points away toward \(k * 30) degrees")
        }
    }

    @Test func leapsAtAClickBeforeItHasCaughtUp() {
        for k in 0..<16 {
            var w = Walkthrough(), touch: ClosedRange<Float>?
            w.wait(0.5)
            let end = w.flick(700, toward: Float(k) * 22.5)
            let far = w.cat.gap(to: end)
            w.cat.handle(.press(.left))
            w.cat.handle(.release)
            w.wait(0.25, at: end) { touch = $0.touch(end, touch) }
            #expect(far > 20 && touch!.lowerBound < 1, "from \(far) points away it came as close as \(touch!.lowerBound), toward \(Float(k) * 22.5) degrees")
        }
    }

    @Test func meowsOncePerBurstOfVolumeChanges() {
        var w = Walkthrough(), meows = 0
        for _ in 0..<5 { w.cat.handle(.volume); w.wait(0.1); meows += w.cat.takeCues().filter { $0 == .meow }.count }
        #expect(meows == 1)
        #expect(w.cat.clip == .meow)
        #expect(w.cat.frame.pose[.mouth] > 0.4)
    }

    @Test func keepsWalkingWhileItMeows() {
        var w = Walkthrough()
        w.run(0.5) { Vec2(500 + 300 * $0, 500) }
        w.cat.handle(.volume)
        var feet: [Float] = []
        w.run(0.6, every: { feet.append($0.frame.pose[.hindLeftF]) }) { Vec2(650 + 300 * $0, 500) }
        #expect(w.cat.frame.pose[.mouth] > 0.4)
        #expect(feet.max()! - feet.min()! > 0.3)
    }

    @Test func rollsWhileScrollingAndLandsOnItsFeet() {
        var w = Walkthrough()
        for _ in 0..<60 { w.cat.handle(.scroll); w.wait(1 / 60) }
        #expect(w.cat.clip == .roll)
        w.wait(1.2)
        #expect(w.cat.clip == .idle)
        #expect(abs(w.cat.frame.pose[.pitch]) < 0.5)
    }

    @Test func spinsInPlaceAndMarksThePointer() {
        var w = Walkthrough()
        w.wait(0.5)
        let before = w.cat.position
        w.cat.handle(.shake(hard: true))
        w.run(1) { Vec2(500 + 400 * $0, 500) }
        #expect(w.cat.position == before)
        #expect(w.cat.isBusy && w.cat.dot > 0.95)
        w.cat.handle(.press(.left))
        #expect(w.cat.clip == .spin, "a click does not interrupt the fall")
        w.wait(3, at: Vec2(900, 500))
        #expect(simd_distance(w.cat.position, Vec2(900, 500)) < 60)
        #expect(w.cat.dot < 0.02)
        #expect(abs(w.cat.frame.pose[.yaw]) < 0.5)
    }

    @Test func runsBackInsteadOfTeleporting() {
        var w = Walkthrough()
        w.cat.handle(.shake(hard: false))
        w.wait(Clip.purr.duration - 0.05, at: Vec2(1500, 500))
        var last = w.cat.position, fastest: Float = 0
        w.wait(1.5, at: Vec2(1500, 500), every: { fastest = max(fastest, simd_distance($0.position, last) * 120); last = $0.position })
        #expect(fastest < 9000 && fastest > 500)
    }

    @Test func calmCatsDoNotSpin() {
        var w = Walkthrough()
        w.cat.calm = true
        w.cat.handle(.shake(hard: true))
        #expect(w.cat.clip == .meow)
        w.wait(1.2)
        w.cat.handle(.scroll)
        #expect(w.cat.clip == .idle)
    }

    @Test func sitsWithASpinnerWhileSomethingLoads() {
        var w = Walkthrough()
        w.cat.handle(.loading(true))
        w.wait(0.5)
        #expect(w.cat.clip == .loading && w.cat.frame.spinner != nil)
        w.run(0.4) { Vec2(500 + 300 * $0, 500) }
        #expect(w.cat.clip == .walk && w.cat.frame.spinner != nil, "it still follows the pointer")
        w.cat.handle(.loading(false))
        w.wait(1, at: Vec2(620, 500))
        #expect(w.cat.clip == .idle && w.cat.frame.spinner == nil)
    }

    @Test func noticesAPointerThatDriftsVerySlowly() {
        var w = Walkthrough(), x: Float = 620
        w.wait(7)
        #expect(w.cat.isAsleep || w.cat.clip == .lieDown)
        for _ in 0..<600 { x += 0.12; w.cat.step(1 / 120, pointer: Vec2(x, 500)) }  // 14 points per second
        #expect(![.sit, .lieDown, .sleep].contains(w.cat.clip))
    }

    @Test func doesNotFlickerWhenLoadingTakesNoTime() {
        var w = Walkthrough()
        w.cat.handle(.loading(true))
        w.wait(0.1)
        w.cat.handle(.loading(false))
        w.wait(0.8)
        #expect(w.cat.clip == .loading)
        w.wait(0.5)
        #expect(w.cat.clip == .idle)
    }
}

@Suite struct Naps {
    @Test func sitsThenLiesDownThenSleeps() {
        var w = Walkthrough(), seen: [Clip] = []
        w.wait(8, every: { if seen.last != $0.clip { seen.append($0.clip) } })
        #expect(seen == [.idle, .sit, .lieDown, .sleep])
        #expect(w.cat.isAsleep && w.cat.isResting)
        #expect(w.cat.frame.pose[.eyes] < 0.05)
    }

    @Test func followsAtOnceWhenWoken() {
        func behind(after nap: Float) -> (Walkthrough, Float) {
            var w = Walkthrough()
            w.wait(nap)
            w.run(0.25) { Vec2(500 + 900 * $0, 500) }
            return (w, simd_distance(w.cat.position, Vec2(725, 500)))
        }
        var (w, late) = behind(after: 8)
        let (_, usual) = behind(after: 1)
        #expect(!w.cat.isAsleep)
        #expect(usual < 170 && late < usual + 12, "\(late) points behind, and \(usual) if it was awake")
        w.wait(0.7, at: Vec2(725, 500))
        #expect(w.cat.clip == .wake, "then it stretches")
        w.wait(0.2, at: Vec2(725, 500))
        #expect(w.cat.gap(to: Vec2(725, 500)) > 1, "with its paws next to the pointer, not under it: \(w.cat.gap(to: Vec2(725, 500))) points")
        w.wait(3.5, at: Vec2(725, 500))
        #expect(w.cat.clip == .sit || w.cat.clip == .idle)
    }

    @Test func staysAwakeWhenAsked() {
        var w = Walkthrough()
        w.cat.naps = false
        w.wait(10)
        #expect(w.cat.clip == .sit)
    }

    @Test func doesNotNapWhileAButtonIsHeld() {
        var w = Walkthrough()
        w.cat.handle(.press(.left))
        w.wait(8)
        #expect(!w.cat.isAsleep)
    }
}

@Suite struct Shaking {
    /// Swings from side to side and reports what was recognized.
    func shake(width: Float, perSecond: Float, slope: Float = 0, seconds: Double = 1) -> ShakeDetector.Shake? {
        var d = ShakeDetector(), found: ShakeDetector.Shake?
        for i in 0..<Int(seconds * 120) {
            let t = Float(i) / 120, x = width / 2 * wave(perSecond * t)
            found = found ?? d.moved(to: Vec2(500 + x, 500 + slope * x), at: Double(t))
        }
        return found
    }

    @Test func tellsGentleFromHard() {
        #expect(shake(width: 60, perSecond: 5) == .gentle)
        #expect(shake(width: 320, perSecond: 5) == .hard)
        #expect(shake(width: 90, perSecond: 2.8) == .gentle, "in no hurry at all")
    }

    @Test func forgetsWhatCameBeforeTheShake() {
        var d = ShakeDetector(), found: ShakeDetector.Shake?
        for i in 0..<60 { found = found ?? d.moved(to: Vec2(300 + Float(i), 500), at: Double(i) / 120) }  // half a second of ambling along
        for i in 60..<140 { found = found ?? d.moved(to: Vec2(360 + 110 * wave(5 * Float(i - 60) / 120), 500), at: Double(i) / 120) }
        #expect(found == .hard)
    }

    @Test func ignoresOrdinaryMovement() {
        #expect(shake(width: 8, perSecond: 6) == nil, "a trembling hand")
        #expect(shake(width: 400, perSecond: 1) == nil, "looking around")
        #expect(shake(width: 100, perSecond: 5, slope: 1.2) == nil, "up and down")
    }
}
