import Foundation
import os
import simd

/// How far a character's feet have to be from the pointer to leave it in plain view, wherever the pointer is and whichever way the character looks.
///
/// A picture reaches far up from the feet, less far to the sides, and hardly at all below them. How far exactly is measured on the character's own outline, so this works for everyone.
public struct Berth: Sendable {
    private static let directions = 72, headings = 24
    /// Free space between a point and the outline, in cat units, for which distances are worked out. Those in between are interpolated.
    private static let margins: [Float] = [0.1, 0.4, 0.9]

    /// How far the picture reaches above the feet, and away from the pointer, while the character waits.
    let height: Float, back: Float
    /// Room for the character and its shadow in any pose, in cat units from the ground point, with y pointing down.
    let box: CGRect
    /// Standing or walking, for every heading one row of directions.
    private let standing: [Vec3]
    /// Running straight at the pointer.
    private let running: [Vec3]

    private static let known = OSAllocatedUnfairLock(initialState: [Pet.Shape: Berth]())

    /// Measures every shape only once. That takes about a hundredth of a second.
    public static func of(_ pet: Pet) -> Berth {
        if let berth = known.withLock({ $0[pet.shape] }) { return berth }
        let berth = Berth(pet)
        known.withLock {
            if $0.count > 40 { $0 = [:] }  // someone is playing with the sliders
            $0[pet.shape] = berth
        }
        return berth
    }

    private init(_ pet: Pet) {
        func outline(_ clip: Clip, _ u: Float, _ heading: Float) -> Silhouette { CatFrame(pet, clip, at: u, heading: heading).silhouette }
        let phases: [Float] = [0, 0.25, 0.5, 0.75]
        /// For one direction and every margin the largest distance that any of the pictures asks for.
        func ask(_ outlines: [Silhouette], _ d: Vec2) -> Vec3 {
            var row = Vec3.zero
            for outline in outlines {
                var t = outline.reach(d) + 1
                for k in (0..<Berth.margins.count).reversed() {
                    t = Berth.reach(outline, d, Berth.margins[k], from: t)
                    row[k] = max(row[k], t)
                }
            }
            return row
        }
        // Corners such as the tips of the ears would make the cat walk around the pointer unevenly.
        func smooth(_ t: [Vec3]) -> [Vec3] { t.indices.map { i in (t[(i + t.count - 1) % t.count] + 2 * t[i] + t[(i + 1) % t.count]) / 4 } }

        var rows: [Vec3] = []
        for h in 0..<Berth.headings {
            let heading = Float(h) * 360 / Float(Berth.headings), outlines = phases.flatMap { [outline(.idle, $0, heading), outline(.walk, $0, heading)] }
            rows += smooth(smooth((0..<Berth.directions).map { ask(outlines, Berth.direction($0)) }))
        }
        standing = rows
        running = smooth(smooth((0..<Berth.directions).map { i in
            let d = Berth.direction(i)
            return ask(phases.flatMap { [outline(.run, $0, Berth.towards(d)), outline(.run, $0 + 0.125, Berth.towards(d))] }, d)
        }))
        let poses = [Clip.idle, .sit, .sleep].flatMap { clip in phases.map { outline(clip, $0, Cat.restHeading) } }
        height = poses.map { $0.reach(Vec2(0, -1)) }.max() ?? 2
        back = poses.map { $0.reach(Vec2(1, 0)) }.max() ?? 1
        // As much larger than the cat's as the character sticks out further than the cat does.
        let mine = pet.shape == Pet.black.shape ? Berth.cat : Berth.extent(pet), cat = Berth.cat, more = simd_max(mine - cat, .zero)
        let b = CatFrame.box, rightward = max(more.z, more.y * 0.4)  // a taller one casts a longer shadow
        box = CGRect(x: b.minX - CGFloat(more.x), y: b.minY - CGFloat(more.y), width: b.width + CGFloat(more.x + rightward), height: b.height + CGFloat(more.y + more.w))
    }

    private static let cat = extent(.black)

    /// How far the picture of someone reaches to the left, up, to the right and down from the feet, whatever they do.
    static func extent(_ pet: Pet) -> Vec4 {
        var most = Vec4.zero
        for heading in stride(from: Float(0), to: 360, by: 30) {
            func look(_ pose: Pose) {
                let o = CatFrame(pose: pose, heading: heading, pet: pet).silhouette
                most = simd_max(most, Vec4(o.reach(Vec2(-1, 0)), o.reach(Vec2(0, -1)), o.reach(Vec2(1, 0)), o.reach(Vec2(0, 1))))
            }
            for clip in Clip.allCases { for u in stride(from: Float(0.05), to: 1, by: 0.18) { look(pet.poses(clip, u)) } }
            for swat in [Clip.left, .both] { look(pet.tap(swat, at: 0.25)) }
        }
        return most
    }

    /// For the project page, which has no time to measure the cat before it shows it.
    var web: String {
        func rows(_ t: [Vec3]) -> String { Web.list(t.flatMap { [$0.x, $0.y, $0.z] }.map { ($0 * 1000).rounded() / 1000 }) }
        return "{ height: \(Web.number(height)), back: \(Web.number(back)), extent: \(Web.list(Berth.cat)),\nrunning: \(rows(running)),\nstanding: \(rows(standing)) }"
    }

    private static func direction(_ i: Int) -> Vec2 {
        let a = 2 * .pi * Float(i) / Float(directions)
        return Vec2(cos(a), sin(a))
    }

    /// The heading of someone who looks in a direction of the screen.
    static func towards(_ d: Vec2) -> Float { degrees(atan2(d.y, d.x)) }

    /// The heading closest to `heading` with which the pointer is still well in view, when it is in direction `d`. Nobody turns further than they have to.
    static func minding(_ d: Vec2, from heading: Float, within: Float = 35) -> Float {
        let straight = towards(d)
        return straight + clamp(wrapDegrees(heading - straight), -within, within)
    }

    /// Comes closer from `start` until only `margin` is left between a point in direction `d` and the outline. `d` has a length of 1.
    static func reach(_ outline: Silhouette, _ d: Vec2, _ margin: Float, from start: Float = 5) -> Float {
        var t = start
        for _ in 0..<40 {
            let free = outline.distance(to: d * t) - margin
            if free < 0.002 || t <= 0 { break }
            t -= free
        }
        return max(0, t)
    }

    /// - Parameters:
    ///   - d: direction from the feet to the pointer.
    ///   - heading: which way the character looks.
    ///   - margin: free space wanted between the pointer and the outline, in cat units.
    ///   - stride: 1 when running, when the paws reach further out.
    func distance(_ d: Vec2, heading: Float, margin: Float, stride: Float) -> Float {
        func split(_ turn: Float, _ n: Int) -> (Int, Int, Float) {
            let at = fract(turn) * Float(n), i = Int(at) % n
            return (i, (i + 1) % n, at - floor(at))
        }
        let (i, j, t) = split(atan2(d.y, d.x) / (2 * .pi), Berth.directions), (a, b, s) = split(heading / 360, Berth.headings)
        func row(_ h: Int) -> Vec3 { lerp(standing[h * Berth.directions + i], standing[h * Berth.directions + j], t) }
        let still = lerp(row(a), row(b), s), fast = lerp(running[i], running[j], t), wanted = lerp(still, fast, stride), m = Berth.margins
        return margin < m[1] ? lerp(wanted.x, wanted.y, (margin - m[0]) / (m[1] - m[0])) : lerp(wanted.y, wanted.z, (margin - m[1]) / (m[2] - m[1]))
    }
}
