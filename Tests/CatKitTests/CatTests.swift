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
    /// Points between the edge of the red dot and the cat's outline. Negative when they touch.
    func gap(to p: Vec2) -> Float { frame.silhouette.distance(to: (p - position) / scale) * scale - pointerWidth }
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
    @Test func runsCloseBehindAFastPointer() {
        var w = Walkthrough()
        let speed: Float = 1600
        w.run(1) { Vec2(500 + speed * $0, 500) }
        let lag = simd_distance(w.cat.position, Vec2(500 + speed, 500)) / speed
        #expect(lag > 0.03 && lag < 0.065, "about 50 ms, as in the original, but was \(lag * 1000) ms")
        #expect(w.cat.clip == .run)
        #expect(abs(wrapDegrees(w.cat.heading)) < 5)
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
                w.wait(0.6, at: end)
                let more = w.cat.gap(to: end) / size.squareRoot() - Cat.gap
                #expect(more > -1 && more < 4, "the usual gap soon after, but it was \(w.cat.gap(to: end)) points at \(k * 15) degrees")
            }
        }
        #expect(covered * 30 <= all, "\(covered) of \(all)")
    }

    @Test func staysWhereItArrives() {
        // Running there and straight on to the usual place would be a lot of turning for nothing.
        for k in 0..<24 {
            var w = Walkthrough()
            w.wait(0.5)
            let end = w.flick(300, toward: Float(k) * 15)
            w.wait(0.3, at: end)
            let place = w.cat.position, heading = w.cat.heading
            #expect(abs(wrapDegrees(heading - Float(k) * 15)) < 40, "it still looks the way it ran")
            w.wait(0.6, at: end)
            #expect(simd_distance(w.cat.position, place) < 5 && abs(wrapDegrees(w.cat.heading - heading)) < 8, "\(k * 15) degrees")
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
                var w = Walkthrough(), nearest = Float.infinity, turned: Float = 0
                w.wait(0.5)
                let end = w.flick(300, toward: Float(k) * 15)
                w.wait(pause, at: end)
                w.cat.handle(.press(paw))
                w.cat.handle(.release)
                w.wait(0.4, at: end) { cat in
                    let paws = cat.frame.landmarks, hits = paw == .left ? paws.frontLeft : paw == .right ? paws.frontRight : (paws.frontLeft + paws.frontRight) / 2
                    nearest = min(nearest, simd_distance(cat.position + hits * cat.scale, end))
                    if cat.time(of: .left, .right, .both) > 0.2 { turned = max(turned, abs(wrapDegrees(cat.heading - Float(k) * 15))) }
                }
                #expect(nearest < 6, "the paw came as close as \(nearest) points at \(k * 15) degrees")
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
            w.wait(Cat.lingers, at: end)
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
        for width in [Float(7.7), 14, Float(Laser.radius)] {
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
        for distance in [30, 90, 300, 900] as [Float] {
            for k in 0..<24 {
                var w = Walkthrough(), last = w.cat.position, speed = Vec2.zero, push = Vec2.zero, worst: Float = 0
                let watch: (Cat) -> Void = { let now = ($0.position - last) * 120; worst = max(worst, simd_distance(now - speed, push)); push = now - speed; speed = now; last = $0.position }
                let end = w.flick(distance, toward: Float(k) * 15, every: watch)
                w.wait(3, at: end, every: watch)
                #expect(worst < 100, "a jolt of \(worst) points/s, \(distance) points toward \(k * 15) degrees")
            }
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
            // To the right as in the original, unless it came from the left.
            #expect((w.cat.position.x > 500) == (start.x >= 500) && abs(w.cat.position.y - 500) < 5)
            #expect(abs(wrapDegrees(w.cat.heading - (start.x >= 500 ? 135 : 45))) < 3)
            #expect(w.cat.dot < 0.02)
        }
    }

    @Test func movementIsSmooth() {
        // A mouse reports 125 times a second, a display draws 120 times: some frames get two reports and some none.
        var w = Walkthrough(), last = w.cat.position, steps: [Float] = []
        w.run(1.2, every: { steps.append(simd_distance($0.position, last)); last = $0.position }) { t in Vec2(500 + 700 * (floor(t * 125) / 125), 500) }
        let cruise = steps.suffix(60)
        #expect(cruise.max()! / cruise.min()! < 1.35, "steps between frames should be even: \(cruise.min()!)...\(cruise.max()!)")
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
        var w = Walkthrough(), random = SeededRandom(seed: 7), last = w.cat.frame.pose, worst: Float = 0
        let lengths: [Channel] = [.pelvisF, .pelvisU, .chestF, .chestU, .headF, .headU, .frontLeftF, .frontLeftU, .frontRightF, .frontRightU, .hindLeftF, .hindRightF, .tailF]
        var p = Vec2(500, 500), v = Vec2.zero
        for _ in 0..<6000 {
            if random.unit() < 0.01 { v = random.unit() < 0.4 ? .zero : Vec2(random.range(-1500, 1500), random.range(-900, 900)) }
            if random.unit() < 0.006 { w.cat.handle([.press(.left), .press(.right), .press(.both), .scroll, .volume, .release, .shake(hard: true), .shake(hard: false)].randomElement(using: &random)!) }
            p += v / 120
            w.cat.step(1 / 120, pointer: p)
            let now = w.cat.frame.pose
            for c in lengths { worst = max(worst, abs(now[c] - last[c])) }
            last = now
        }
        #expect(worst < 0.34, "largest move between two frames at 120 Hz: \(worst) units")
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

    @Test func dragsWithItsPawsOut() {
        var w = Walkthrough()
        w.cat.handle(.press(.left))
        w.run(0.4) { Vec2(500 + 300 * $0, 500) }
        #expect(w.cat.isDragging)
        w.wait(0.8, at: Vec2(620, 500))
        #expect(w.cat.clip == .stretch)
        w.cat.handle(.release)
        w.wait(0.2, at: Vec2(620, 500))
        #expect(w.cat.clip == .idle && !w.cat.isDragging)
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
        #expect(usual < 85 && late < usual + 12, "\(late) points behind, and \(usual) if it was awake")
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
