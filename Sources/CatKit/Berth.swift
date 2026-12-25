import Foundation
import os
import simd

/// How far a character's feet have to be from the pointer to leave it in plain view, for every direction.
///
/// A picture reaches far up from the feet, less far to the sides, and hardly at all below them. How far exactly is measured on the character's own outline, so this works for everyone.
struct Berth {
    static let directions = 72
    /// Free space between a point and the outline, in cat units, for which distances are worked out. Those in between are interpolated.
    private static let margins: [Float] = [0.1, 0.4, 0.9]

    /// How far the picture reaches above the feet, and away from the pointer, while the character waits.
    let height: Float, back: Float
    private let waiting: [Vec3], walking: [Vec3], running: [Vec3]

    private static let known = OSAllocatedUnfairLock(initialState: [Pet.ID: Berth]())
    /// Measures everyone only once.
    static func of(_ pet: Pet) -> Berth {
        if let berth = known.withLock({ $0[pet.id] }) { return berth }
        let berth = Berth(pet)
        known.withLock { $0[pet.id] = berth }
        return berth
    }

    init(_ pet: Pet) {
        func frame(_ clip: Clip, _ u: Float, _ heading: Float) -> CatFrame { CatFrame(pet, clip, at: u, heading: heading) }
        let phases = stride(from: Float(0), to: 1, by: 0.25)
        /// For every direction the largest distance that any of the pictures asks for.
        func table(_ pictures: (Vec2) -> [CatFrame]) -> [Vec3] {
            let raw: [Vec3] = (0..<Berth.directions).map { i in
                let d = Berth.direction(i), outlines = pictures(d).map(\.silhouette)
                var row = Vec3.zero
                for (k, margin) in Berth.margins.enumerated() { row[k] = outlines.map { Berth.reach($0, d, margin) }.max() ?? 0 }
                return row
            }
            // Corners such as the tips of the ears would make the cat walk around the pointer unevenly.
            func smooth(_ t: [Vec3]) -> [Vec3] { t.indices.map { i in (t[(i + t.count - 1) % t.count] + 2 * t[i] + t[(i + 1) % t.count]) / 4 } }
            return smooth(smooth(raw))
        }
        waiting = table { d in phases.flatMap { [frame(.idle, $0, Berth.watching(d)), frame(.walk, $0, Berth.watching(d))] } }
        walking = table { d in phases.map { frame(.walk, $0, Berth.following(d)) } }
        running = table { d in stride(from: Float(0), to: 1, by: 0.125).map { frame(.run, $0, Berth.following(d)) } }
        let poses = [Clip.idle, .sit, .sleep].flatMap { clip in phases.map { frame(clip, $0, Cat.restHeading).silhouette } }
        height = poses.map { $0.reach(Vec2(0, -1)) }.max() ?? 2
        back = poses.map { $0.reach(Vec2(1, 0)) }.max() ?? 1
    }

    private static func direction(_ i: Int) -> Vec2 {
        let a = 2 * .pi * Float(i) / Float(directions)
        return Vec2(cos(a), sin(a))
    }

    /// A cat that is after the pointer looks straight at it.
    private static func following(_ d: Vec2) -> Float { degrees(atan2(d.y, d.x)) }

    /// The way a waiting cat looks when the pointer is in direction `d`: towards it, but with its face to the viewer.
    static func watching(_ d: Vec2) -> Float {
        guard d.y > 0 else { return d.x > 0 ? 45 : 135 }
        return clamp(degrees(atan2(d.y, d.x)), 45, 135)
    }

    /// Comes closer from far away until only `margin` is left between a point in direction `d` and the outline.
    static func reach(_ outline: Silhouette, _ d: Vec2, _ margin: Float) -> Float {
        let n = simd_normalize(d)
        var t: Float = 5
        for _ in 0..<40 {
            let free = outline.distance(to: n * t) - margin
            if free < 0.002 || t <= 0 { break }
            t -= free
        }
        return max(0, t)
    }

    /// - Parameters:
    ///   - d: direction from the feet to the pointer.
    ///   - margin: free space wanted between the pointer and the outline, in cat units.
    ///   - waits: 1 when the cat waits or walks around the pointer, 0 when it is after it.
    ///   - stride: 1 when running, when the paws reach further out.
    func distance(_ d: Vec2, margin: Float, waits: Float, stride: Float) -> Float {
        let turn = atan2(d.y, d.x) / (2 * .pi), at = fract(turn) * Float(Berth.directions), i = Int(at) % Berth.directions, j = (i + 1) % Berth.directions, t = at - floor(at)
        let after = lerp(lerp(walking[i], walking[j], t), lerp(running[i], running[j], t), stride), row = lerp(after, lerp(waiting[i], waiting[j], t), waits), m = Berth.margins
        return margin < m[1] ? lerp(row.x, row.y, (margin - m[0]) / (m[1] - m[0])) : lerp(row.y, row.z, (margin - m[1]) / (m[2] - m[1]))
    }
}
