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
}

@Suite struct Following {
    @Test func feetStayCloseBehindAMovingPointer() {
        var w = Walkthrough()
        let speed: Float = 1200
        w.run(1) { Vec2(500 + speed * $0, 500) }
        let lag = simd_distance(w.cat.position, Vec2(500 + speed, 500)) / speed
        #expect(lag > 0.03 && lag < 0.065, "about 50 ms, as in the original, but was \(lag * 1000) ms")
        #expect(w.cat.clip == .run)
        #expect(abs(wrapDegrees(w.cat.heading)) < 5)
    }

    @Test func pawEndsUpOnThePointer() {
        for start in [Vec2(200, 200), Vec2(900, 300), Vec2(500, 900)] {
            var w = Walkthrough(at: start)
            w.run(0.4) { lerp(start, Vec2(500, 500), $0 / 0.4) }
            w.wait(1.2)
            #expect(simd_distance(w.cat.position, Vec2(500, 500) + Cat.restOffset * w.cat.scale) < 0.5)
            #expect(abs(wrapDegrees(w.cat.heading - Cat.restHeading)) < 1)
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
        var w = Walkthrough()
        w.wait(8)
        w.run(0.25) { Vec2(500 + 900 * $0, 500) }
        #expect(!w.cat.isAsleep)
        #expect(simd_distance(w.cat.position, Vec2(725, 500)) < 70)
        w.wait(0.7, at: Vec2(725, 500))
        #expect(w.cat.clip == .wake, "then it stretches")
        w.wait(2.5, at: Vec2(725, 500))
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
