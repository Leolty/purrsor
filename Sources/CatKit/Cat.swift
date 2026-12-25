import Foundation
import simd

/// The cat that is after the pointer.
///
/// The pointer itself is a dot that the app draws where the hand puts it. The cat runs behind that dot and stops where it arrives, ready to pounce on it. After a quiet moment it strolls to its usual place beside the dot. It never stays on it.
///
/// It knows nothing about windows or events: tell it what happened, step it once per frame with the pointer's position, then ask it for a picture.
/// Positions are in points with y pointing down.
public struct Cat {
    public enum Paw: Sendable { case left, right, both }

    public enum Event {
        /// A mouse button went down.
        case press(Paw)
        /// All mouse buttons are up again.
        case release
        case scroll
        case volume
        case shake(hard: Bool)
        /// Something started or finished loading.
        case loading(Bool)
        /// Plays one animation from start to end.
        case perform(Clip)
    }

    /// Something the app should make audible.
    public enum Cue: Equatable { case meow, purr }

    /// Points per cat unit at normal size.
    public static let standardScale: Float = 40.5
    /// Which way the cat faces when it waits to the right of the pointer: down and to the left, with a front paw next to it.
    public static let restHeading: Float = 135
    /// Points between the edge of the pointer and the cat's outline, at normal size. It is the same in every pose.
    public static let gap: Float = 6
    /// Seconds the cat stays where it arrived before it strolls home. A click is likely until then.
    public static let lingers: Float = 1.1
    /// Seconds without anything happening until the cat sits, lies down and is asleep.
    public static let sitsAfter: Float = 3, liesDownAfter: Float = 5.2

    // MARK: Settings

    /// 1 is normal size.
    public var size: Float = 1
    /// Lowered by the app while a menu is open, as in the original, so that the menu can be read.
    public var shrink: Float = 1
    /// How much room the pointer takes up on either side of its middle, in points. The cat keeps the same gap to every shape.
    public var pointerWidth = Float(Laser.radius)
    /// The screen the pointer is on, as its top left and bottom right corner. The cat stays inside.
    public var yard: (min: Vec2, max: Vec2)?
    public var naps = true
    /// Leaves out rolling and spinning, for people who have asked their Mac for less motion.
    public var calm = false
    /// Who it is. The cat by default.
    public var pet = Pet.black { didSet { if pet.shape != oldValue.shape { berth = Berth.of(pet) } } }

    // MARK: State

    /// The ground point under the cat.
    public var position: Vec2 { body.position + leap.position * scale }
    public var velocity: Vec2 { body.velocity }
    public var heading: Float { facing.x }
    /// Points per cat unit right now.
    public var scale: Float { Cat.standardScale * zoom.x }
    /// What the cat is doing, and how far it is through it, from 0 to 1.
    public var clip: Clip { action ?? base }
    public var progress: Float { action == nil ? baseTime : actionTime }
    public private(set) var isLoading = false
    public private(set) var isDragging = false
    /// From 0 to 1: how far the cat is from its place beside the pointer, for people who want to see the dot only then.
    public private(set) var dot: Float = 0
    /// True while the cat stays where it is and lets the pointer go.
    public var isBusy: Bool { action == .spin || action == .purr }
    public var isAsleep: Bool { base == .sleep && action == nil }
    /// True when nothing but breathing is going on, so the app can draw fewer frames.
    public var isResting: Bool { action == nil && !isMoving && goesHome && chase.settled > 0.99 && waits.t == 1 && abs(room - wantedRoom) < 0.1 && rest > 0.6 && dot < 0.01 && fadeAge > 0.5 }

    private var pointer: Vec2
    private var body: Spring2
    private var facing = Spring(Cat.restHeading)
    private var zoom = Spring(1)
    private var berth = Berth.of(.black)
    private var chase: Chase           // where the cat wants to stand
    private var waits = (from: Clip.idle, to: Clip.idle, t: Float(1))  // the poses it waits in, before and now: a sleeping cat takes up other room than a standing one
    private var room: Float = 0        // free space that belongs to the pointer, in points
    private var pace: Float = 0       // the pointer's speed, smoothed
    private var lead = Vec2.zero       // how far ahead the cat has to be sent to be seen in the right place, in points
    private var leap = Spring2()       // how far it has jumped towards the pointer to swat at it, in cat units
    private var stretch: Float = 0     // 0 when it swats at the ground, 1 when it taps something as high above it as its arm can reach
    private var goesHome = true        // the pointer has been quiet for a moment
    private var camp: Vec2             // where the pointer has been lately, give or take a few points
    private var quiet: Float = 0       // seconds since it left that place or was clicked
    private var still: Float = 1      // seconds since the pointer moved
    private var anchor: Vec2          // where it was then
    private var rest: Float = 0       // seconds since anything happened
    private var eagerness: Float = 1  // 0 just after being busy, so that the cat runs back instead of teleporting
    private var clock: Float = 0
    private var held = false
    private var pressedAt = Vec2.zero
    private var isMoving = false, isRunning = false
    private var stride: Float = 0     // 1 while running, when the paws reach further out
    private var gait: Float = 1       // 1 at a brisk walk. When it goes slower, it takes smaller steps
    private var woke: Float = -10     // when the cat was last startled out of its sleep

    private var base = Clip.idle, baseTime: Float = 0
    private var action: Clip?, actionTime: Float = 0
    private var isLoadingWanted = false, loadingUntil: Float = 0  // most apps open in no time; sitting down for less than a second would only look nervous
    private var rolling: Float = 0    // clock time until which to keep rolling

    private var shown = Clip.idle.pose(at: 0)
    private var fade = Pose.Storage.zero, fadeAge: Float = 1
    private var takes = 0             // counts actions, so that starting the same one again also counts as a change
    private var composed: (Clip, Int, Bool) = (.idle, 0, false)
    private var cues: [Cue] = []

    public init(at pointer: Vec2) {
        self.pointer = pointer
        anchor = pointer
        camp = pointer
        body = Spring2(pointer)
        chase = Chase(berth, .init(pointer: pointer, scale: Cat.standardScale, margin: 0.2, pace: 0, heading: Cat.restHeading, stride: 0, eagerness: 1, goesHome: true, stance: { Stance(from: CatFrame(.black, .idle, at: 0.25, heading: $0).silhouette, to: nil, t: 1) }))
        jump(to: pointer)
    }

    /// What decides where the cat goes.
    private var situation: Chase.Situation {
        .init(pointer: pointer, scale: scale, margin: room / scale, pace: pace, heading: facing.x, stride: stride, eagerness: eagerness, goesHome: goesHome, stance: { [pet, waits] heading in
            func outline(_ pose: Clip) -> Silhouette { CatFrame(pet, pose, at: 0.25, heading: heading).silhouette }
            return waits.t == 1 ? Stance(from: outline(waits.to), to: nil, t: 1) : Stance(from: outline(waits.from), to: outline(waits.to), t: waits.t)
        }, yard: yard)
    }

    private var wantedRoom: Float { pointerWidth + Cat.gap * size.squareRoot() }

    // MARK: Events

    public mutating func handle(_ event: Event) {
        switch event {
        case .press(let paw):
            rest = 0
            quiet = 0
            held = true
            pressedAt = pointer
            // A second click while the paw is still going up belongs to the same swat.
            if let a = action, a.isSwat, actionTime < 0.3 { return }
            start(paw == .left ? .left : paw == .right ? .right : .both)
        case .release:
            rest = 0
            quiet = 0
            held = false
            isDragging = false
        case .scroll:
            rest = 0
            guard !calm else { return }
            rolling = clock + 0.12
            if action != .roll { start(.roll) }
        case .volume:
            rest = 0
            if action == .meow, actionTime < 0.7 { return }
            start(.meow)
        case .shake(let hard):
            rest = 0
            if calm { start(.meow) } else { start(hard ? .spin : .purr) }
        case .loading(let on):
            rest = 0
            isLoadingWanted = on
            if on, !isLoading { isLoading = true; loadingUntil = clock + 1.2 }
        case .perform(let clip):
            rest = 0
            switch clip {
            case .sit: rest = Cat.sitsAfter
            case .lieDown, .sleep: rest = Cat.liesDownAfter
            case .idle, .walk, .run: action = nil; takes += 1
            case .roll: rolling = clock + 1; start(.roll)
            default: start(clip)
            }
        }
    }

    private mutating func start(_ clip: Clip, at time: Float = 0) {
        if isBusy, clip != .spin { return }
        action = clip
        actionTime = time
        takes += 1
        if clip == .meow { cues.append(.meow) }
        if clip == .purr { cues.append(.purr) }
    }

    /// Sounds to play since the last call.
    public mutating func takeCues() -> [Cue] { defer { cues = [] }; return cues }

    /// Puts the cat next to the pointer at once, for when it appears.
    public mutating func jump(to p: Vec2) {
        pointer = p
        anchor = p
        camp = p
        base = .idle
        zoom.snap(to: size * shrink)
        pace = 0; lead = .zero; still = 1; quiet = 0; goesHome = true; rest = 0; eagerness = 1; stride = 0; dot = 0
        leap.snap(to: .zero); stretch = 0
        facing.snap(to: Cat.restHeading)
        waits = (.idle, .idle, 1)
        room = wantedRoom
        chase = Chase(berth, situation)
        body.snap(to: p + chase.home * scale)
        facing.snap(to: chase.homeHeading)
        action = nil; takes += 1; isMoving = false; held = false; isDragging = false; isLoading = false; isLoadingWanted = false
    }

    // MARK: Every frame

    public mutating func step(_ elapsed: Float, pointer p: Vec2) {
        let dt = clamp(elapsed, 0, 0.1)
        guard dt > 0 else { return }
        clock += dt
        let moved = p - pointer
        pointer = p
        pace += (simd_length(moved) / dt - pace) * (1 - exp(-dt * 16))
        // Measured from where it last counted as moved, so that drifting very slowly is noticed too.
        if simd_distance(p, anchor) > 0.8 {
            if isAsleep || base == .lieDown { woke = clock }
            anchor = p
            still = 0
            rest = 0
        } else {
            still += dt
            rest += dt
        }
        if held, simd_distance(p, pressedAt) > 8 { isDragging = true }
        if held { rest = 0 }
        if held || action == .wake { quiet = 0 }
        if goesHome {
            // A hand that trembles or drifts a little is not going anywhere.
            camp += (p - camp) * (1 - exp(-dt * 2))
            if simd_distance(p, camp) > 14 { goesHome = false; quiet = 0; camp = p }
        } else {
            if simd_distance(p, camp) > 4 { camp = p; quiet = 0 } else { quiet += dt }
            if quiet >= Cat.lingers { goesHome = true; camp = p }
        }
        if isLoading, !isLoadingWanted, clock > loadingUntil { isLoading = false; rest = 0 }
        zoom.step(to: size * shrink, omega: 14, dt: dt)

        follow(dt, moved)
        pounce(dt)
        advance(dt)
        choose()
        compose(dt)

        let lost: Float = isBusy ? 1 : ramp(0.25, 0.6, simd_distance(position, p + chase.home * scale) / scale)
        dot += (lost - dot) * (1 - exp(-dt * (lost > dot ? 12 : 16)))
    }

    /// The gap to the pointer is the same in every pose and to every shape, so the cat shuffles a little when one of them changes.
    private mutating func shuffle(_ dt: Float) {
        room += (wantedRoom - room) * (1 - exp(-dt * 7))
        var pose: Clip = switch base { case .sit, .loading: .sit; case .lieDown, .sleep: .sleep; default: .idle }
        let isStretching = action == .wake && actionTime < 0.66  // for that it takes a step back
        if isStretching { pose = .stretch }
        if pose != waits.to { waits = (waits.t > 0.5 ? waits.to : waits.from, pose, 0) }
        waits.t = isMoving ? 1 : min(1, waits.t + dt / (isStretching ? 0.7 : 0.4))
    }

    /// Moves and turns the cat, unless it is busy with a trick.
    private mutating func follow(_ dt: Float, _ moved: Vec2) {
        if isBusy {
            body.velocity = .zero
            chase.stay(at: (body.position - pointer) / scale)
            lead = .zero
            eagerness = 0
            isMoving = false
            turn(to: Cat.restHeading, omega: 6, dt)  // so that it falls the way it always does
            goesHome = false
            return
        }
        eagerness = min(1, eagerness + dt / 0.6)
        shuffle(dt)
        let omega = lerp(10, 45, ease(eagerness)), before = chase.spot * scale
        chase.step(dt, moved / scale, berth, situation)
        // At a steady speed the spring trails by 2 / omega seconds, so the cat is sent ahead by as much. A mouse reports unevenly, so this must not follow its speed too closely.
        var goes = moved + chase.spot * scale - before
        let limit = simd_length(moved)
        if simd_length(goes) > limit { goes *= limit / simd_length(goes) }
        lead += (2 / omega / dt * goes - lead) * (1 - exp(-dt * 20))
        body.step(to: pointer + chase.spot * scale + lead, omega: omega, dt: dt)

        let v = body.velocity, speed = simd_length(v) / size
        isMoving = speed > (isMoving ? 14 : 34)
        isRunning = isMoving && speed > (isRunning ? 340 : 430)
        stride += ((isRunning ? 1 : 0) - stride) * (1 - exp(-dt * 14))
        gait += (ramp(0, 90, speed) - gait) * (1 - exp(-dt * 18))
        let ahead = pointer - body.position
        if goesHome {
            // On the way it keeps an eye on the pointer, and over the last steps it turns its face to the viewer.
            let way = Berth.minding(ahead, from: chase.homeHeading), arrives = ramp(0, 0.7, chase.settled)
            turn(to: way + wrapDegrees(chase.homeHeading - way) * arrives, omega: lerp(6, 9, arrives), dt)
        } else if speed > 90, simd_dot(v, ahead) > 0 {
            turn(to: Berth.towards(v), omega: 17, dt)
        } else {
            turn(to: Berth.minding(ahead, from: facing.x), omega: 13, dt)
        }
    }

    /// Jumps at the pointer to swat at it, from wherever it is and whichever way it looks, and back. At home its paw is long enough.
    ///
    /// What is above it, it taps with a raised arm. If it landed on it instead, its back would hide the very thing that was clicked.
    private mutating func pounce(_ dt: Float) {
        var goal = Vec2.zero
        if let a = action, a.isSwat, !goesHome {
            if actionTime < 0.62 {
                let (low, high) = pet.reach(a), view = Camera.basis(heading: facing.x), from = view * low, to = view * high, aim = (pointer - body.position) / scale
                let wanted: Float = clamp((-aim.y - from.y) / max(0.1, to.y - from.y), 0, 1)
                stretch = actionTime * a.duration < 0.02 ? wanted : stretch + (wanted - stretch) * (1 - exp(-dt * 25))
                let paw = lerp(from, to, stretch)
                goal = aim - Vec2(paw.x, -paw.y)
                let far = simd_length(goal)
                if far > 2.8 { goal *= 2.8 / far }
            }
        } else {
            stretch = 0
        }
        leap.step(to: goal, omega: goal == .zero ? 13 : 40, dt: dt)
        if goal == .zero, simd_length(leap.position) < 0.002, simd_length(leap.velocity) < 0.02 { leap.snap(to: .zero) }
    }

    /// Turns the short way round. For an about-turn it goes past the viewer, not past its tail.
    private mutating func turn(to target: Float, omega: Float, _ dt: Float) {
        var d = wrapDegrees(target - facing.x)
        if abs(d) > 150, abs(facing.v) < 200 {
            let other = d - (d > 0 ? 360 : -360)
            if abs(wrapDegrees(facing.x + other / 2 - 90)) < abs(wrapDegrees(facing.x + d / 2 - 90)) { d = other }
        }
        facing.step(to: facing.x + d, omega: omega, dt: dt)
        facing.x = wrapDegrees(facing.x)
    }

    private mutating func advance(_ dt: Float) {
        if let a = action {
            actionTime += dt / a.duration
            if actionTime >= 1 {
                if a == .roll, clock < rolling { actionTime = fract(actionTime) } else { action = nil; takes += 1 }
            }
        }
        switch base {
        case .walk, .run:
            // Feet keep pace with the ground, within what still reads as walking.
            let stride: Float = base == .run ? 3.0 : 0.95
            let rate = simd_length(body.velocity) / (stride * scale)
            baseTime = fract(baseTime + dt * (base == .run ? clamp(rate, 2.2, 3.3) : clamp(rate, 1.0, 2.3)))
        default:
            baseTime += dt / base.duration
            if baseTime >= 1 { baseTime = base.loops || base == .stretch ? fract(baseTime) : 1 }
        }
    }

    /// Decides what the cat does when it is not in the middle of something.
    private mutating func choose() {
        var next: Clip
        if isMoving {
            next = isRunning ? .run : .walk
        } else if isLoading {
            next = .loading
        } else if isDragging {
            next = .stretch
        } else if rest < Cat.sitsAfter {
            next = .idle
            // Woken by a nudge and left alone again: have a good stretch.
            if clock - woke < 1.6, still > 0.12, action == nil { woke = -10; start(.wake, at: 0.30) }
        } else if rest < Cat.liesDownAfter || !naps {
            next = .sit
        } else {
            next = base == .sleep || (base == .lieDown && baseTime >= 1) ? .sleep : .lieDown
        }
        if action == .wake, still < 0.1 { action = nil; takes += 1 }
        if next != base {
            // From walking to running and back, the legs carry on where they are.
            if !(isMoving && (base == .walk || base == .run)) { baseTime = next == .lieDown ? 0.40 : 0 }
            base = next
        }
    }

    /// Works out the pose. Whenever the cat changes what it does, the difference to the last pose fades away over a few frames, so nothing ever jumps.
    private mutating func compose(_ dt: Float) {
        var target = pet.poses(base, baseTime)
        if base == .walk, gait < 1 { target = .mix(pet.poses(.idle, 0), target, lerp(0.25, 1, gait)) }
        if let a = action {
            let top = stretch > 0 ? .mix(pet.poses(a, actionTime), pet.tap(a, at: actionTime), stretch) : pet.poses(a, actionTime)
            if isMoving, let weights = Cat.overlays[a] {
                target.values += (top.values - target.values) * weights
                for c in [Channel.happy, .dizzy, .ball] { target[c] = top[c] }
            } else {
                target = top
            }
        }
        if composed != (base, takes, isMoving) {
            composed = (base, takes, isMoving)
            fade = shown.values - target.values
            for c in [Channel.yaw, .pitch, .roll] { fade[c.rawValue] = wrapDegrees(fade[c.rawValue]) }
            for c in [Channel.happy, .dizzy, .ball] { fade[c.rawValue] = 0 }
            fadeAge = 0
        }
        fadeAge += dt
        fade *= exp(-dt * 17)
        shown = Pose(values: target.values + fade)
        shown[.shiftU] += min(0.55, 0.045 * simd_length(leap.velocity))  // off the ground while it jumps
    }

    /// While the cat is on the move its legs keep walking, and only these parts take part in an action.
    private static let overlays: [Clip: Pose.Storage] = {
        func weights(_ full: [Channel], _ half: [Channel] = [.headF, .headU]) -> Pose.Storage {
            var w = Pose.Storage.zero
            for c in full { w[c.rawValue] = 1 }
            for c in half { w[c.rawValue] = 0.5 }
            return w
        }
        let face: [Channel] = [.headYaw, .headPitch, .headRoll, .eyes, .mouth, .earSpread]
        let left: [Channel] = [.frontLeftF, .frontLeftL, .frontLeftU], right: [Channel] = [.frontRightF, .frontRightL, .frontRightU]
        return [.meow: weights(face), .left: weights(face + left), .right: weights(face + right), .both: weights(face + left + right)]
    }()

    // MARK: Drawing

    /// Room for the picture in any pose, in cat units from the ground point, with y pointing down.
    public var box: CGRect { berth.box }

    public var frame: CatFrame {
        CatFrame(pose: shown, heading: facing.x, pet: pet, spinner: isLoading ? fract(floor(clock * 10) / 8) : nil)
    }
}

/// Recognizes the pointer being shaken from side to side.
public struct ShakeDetector {
    public enum Shake { case gentle, hard }

    private var track: [(time: Double, at: Vec2)] = []
    private var quietUntil = -Double.infinity

    public init() {}

    public mutating func reset() { track.removeAll(keepingCapacity: true) }

    /// Call whenever the pointer has moved.
    public mutating func moved(to p: Vec2, at time: Double) -> Shake? {
        track.append((time, p))
        track.removeAll { time - $0.time > 0.8 }
        guard time > quietUntil, track.count >= 8 else { return nil }
        // Count the places where it turned around after a real swing. Distance and time count from the first of them, so that whatever came before the shake makes no difference.
        var turns = 0, direction: Float = 0, extreme = track[0].at.x, path = Vec2.zero, since = track[0].time
        for (a, b) in zip(track, track.dropFirst()) {
            let d = b.at - a.at
            if d.x != 0 {
                let s: Float = d.x > 0 ? 1 : -1
                if s != direction {
                    if abs(a.at.x - extreme) > 14 {
                        turns += 1
                        if turns == 1 { path = .zero; since = a.time }
                    }
                    extreme = a.at.x
                    direction = s
                }
            }
            path += Vec2(abs(d.x), abs(d.y))
        }
        guard turns >= 4, path.x > path.y * 1.5 else { return nil }
        let speed = Double(path.x) / max(0.12, time - since)
        reset()
        quietUntil = time + 0.7
        return speed > 1750 ? .hard : .gentle
    }
}
