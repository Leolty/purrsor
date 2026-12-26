import CoreGraphics
import Foundation
import simd
import Testing
@testable import CatKit

extension Taste {
    init(_ sizes: [Size: Float]) { self.init(); for (size, value) in sizes { self[size] = value } }

    /// Everything as large as it gets, and everything as small as it gets.
    static let extremes = [Taste(Dictionary(uniqueKeysWithValues: Size.allCases.map { ($0, $0.range.upperBound) })), Taste(Dictionary(uniqueKeysWithValues: Size.allCases.map { ($0, $0.range.lowerBound) }))]
}

@Suite struct Tastes {
    @Test(arguments: Pet.all) func nothingChosenChangesNothing(pet: Pet) {
        #expect(pet.with(Taste()) == pet)
        #expect(pet.with(Taste()).shape == pet.shape)
    }

    @Test func slidersStayInTheirRangeAndFindTheMiddleAgain() {
        var taste = Taste()
        for size in Taste.Size.allCases {
            taste[size] = 99
            #expect(taste[size] == size.range.upperBound)
            taste[size] = -99
            #expect(taste[size] == size.range.lowerBound)
            taste[size] = 1.013
            #expect(taste[size] == 1)
        }
        #expect(taste == Taste(), "back in the middle there is nothing left to undo")
    }

    @Test func survivesBeingSaved() throws {
        var taste = Taste.extremes[0]
        taste.fur = Vec3(0.1, 0.2, 0.3)
        taste.eyes = Vec3(1, 0, 0.5)
        taste.border = .one
        taste.marks = .zero
        taste.pattern = .socks
        let saved = try JSONEncoder().encode(["black": taste])
        #expect(try JSONDecoder().decode([String: Taste].self, from: saved) == ["black": taste])
        #expect(try JSONDecoder().decode(Taste.self, from: Data("{}".utf8)) == Taste(), "what an older version did not know is simply not chosen")
    }

    @Test func eyesAndFoldsNeverDisappearInTheFur() {
        // Closed eyes and the lines between body parts are drawn right on the fur.
        for pet in Pet.all {
            for f in 0..<125 {
                for e in [Vec3(0.885, 0.710, 0.275), Vec3(0.35, 0.72, 1), .one, .zero, Vec3(0.9, 0.3, 0.2)] {
                    var taste = Taste()
                    taste.fur = Vec3(Float(f % 5), Float(f / 5 % 5), Float(f / 25)) / 4
                    taste.eyes = e
                    let look = pet.with(taste).look, fur = Look.brightness(look.fur)
                    #expect(abs(Look.brightness(look.eyes.lines) - fur) > 0.1, "closed eyes on \(look.fur)")
                    #expect(simd_distance(look.folds, look.fur) > 0.05 || look.fur == .zero, "folds on \(look.fur)")
                    #expect(look.eyes.inside != nil || Look.isDark(look.fur), "light fur needs a pupil")
                }
            }
        }
    }

    @Test(arguments: Taste.extremes) func keepsTheSameDistanceFromThePointer(taste: Taste) {
        for pet in Characters.everyone {
            var w = Walkthrough()
            w.cat.pet = pet.with(taste)
            for (seconds, clip) in [(Float(2.5), Clip.idle), (2.2, .sit), (6, .sleep)] {
                w.wait(seconds)
                #expect(w.cat.clip == clip)
                #expect(abs(w.cat.gap(to: Vec2(500, 500)) - Cat.gap) < 0.9, "\(pet.name), \(clip): \(w.cat.gap(to: Vec2(500, 500))) points")
            }
        }
    }

    @Test(arguments: Taste.extremes) func stillHitsWhatIsClicked(taste: Taste) {
        for k in 0..<12 {
            var w = Walkthrough(), touch: ClosedRange<Float>?
            w.cat.pet = Pet.black.with(taste)
            w.wait(1.5)
            let end = w.flick(140, toward: Float(k) * 30)
            w.wait(0.3, at: end)
            w.cat.handle(.press(.left))
            w.cat.handle(.release)
            w.wait(0.5, at: end) { cat in
                if cat.isStriking { touch = cat.touch(end, touch) }
            }
            #expect(touch.map { $0.lowerBound > -19 && $0.lowerBound < 1 } ?? false, "toward \(k * 30) degrees it ends up \(touch.debugDescription) points away from the mark")
        }
    }

    @Test func aNewLookDoesNotDisturbTheCat() {
        // The sliders change it many times a second, whatever it is doing.
        var w = Walkthrough(), furthest: Float = 0
        w.wait(1.2)
        for i in 0..<12 {
            var taste = Taste()
            taste[.ears] = 1 + Float(i) * 0.04
            w.cat.pet = Pet.black.with(taste)
            let before = w.cat.position
            w.wait(1 / 30)
            furthest = max(furthest, simd_distance(before, w.cat.position))
            #expect(w.cat.clip == .idle)
        }
        #expect(furthest < 3, "\(furthest) points in a thirtieth of a second")
    }
}

@Suite struct Characters {
    static let everyone = Pet.all + [.fox]

    @Test func thereIsRoomForTheirPatches() {
        #expect(Slot.count.rawValue == Slot.patches.rawValue + 3 * Look.mostPatches)
    }

    @Test func canBeToldApart() {
        #expect(Set(Pet.all.map(\.id)).count == Pet.all.count)
        #expect(Set(Pet.all.map(\.name)).count == Pet.all.count)
        #expect(Pet.named("nobody").id == Pet.all[0].id, "a character that is gone does not break anyone's settings")
        for pet in Pet.all { #expect(Pet.named(pet.id) == pet) }
    }

    @Test(arguments: Characters.everyone) func isBuiltSensibly(pet: Pet) {
        let b = pet.build
        for size in [b.skull.min(), b.jaw.min(), b.leg.min(), b.earShape.min(), b.tail.x, b.tail.y, b.tail.z, b.tailLength, b.girth, b.headBlend.min(), b.bodyBlend.min()] { #expect(size > 0 && size < 4) }
        for i in 0...12 { #expect((0.01...0.5).contains(b.tailRadius(at: Float(i) / 12)), "thickness of the tail at \(i) twelfths") }
        #expect((0...0.3).contains(pet.look.outline) && (0.03...0.3).contains(pet.look.eyes.radius))
    }

    @Test(arguments: Characters.everyone) func isComplete(pet: Pet) {
        #expect(!pet.id.isEmpty && !pet.name.isEmpty && !pet.word.isEmpty)
        #expect(Lettering.canWrite(pet.word), "the bubble has no brush strokes for some letter of \(pet.word)")
        for pattern in Look.Pattern.allCases {
            var taste = Taste()
            taste.pattern = pattern
            #expect(pet.with(taste).look.allPatches.count <= Look.mostPatches)
        }
        for sound in [pet.call?(1), pet.purr?(1)].compactMap({ $0 }) { #expect(sound.count > 1000 && sound.allSatisfy { $0.isFinite && abs($0) <= 1 }) }
    }

    @Test(arguments: Characters.everyone) func movesLikeSomeoneAlive(pet: Pet) {
        for clip in Clip.allCases {
            for i in 0...40 {
                let a = pet.poses(clip, Float(i) / 40), b = pet.poses(clip, Float(i) / 40 + 0.002)
                let change = max((a.values - b.values).max(), (b.values - a.values).max())
                #expect(change < 40, "\(clip) jumps at \(Float(i) / 40)")  // also catches numbers that are not finite
            }
        }
    }
}

/// Everyone there is, also with everything as large and as small as it gets.
@Suite(.enabled(if: CatRenderer.preferredDevice() != nil)) struct Pictures {
    static let everyone = Characters.everyone + Taste.extremes.flatMap { taste in Characters.everyone.map { $0.with(taste) } }

    @Test(arguments: Clip.allCases) func everyoneFitsTheirFrame(clip: Clip) throws {
        // The app draws into a box of this size, so nothing may touch its edges.
        let renderer = try CatRenderer(), scale: Float = 16
        for (i, pet) in Self.everyone.enumerated() {
            let box = Berth.of(pet).box, w = Int(Float(box.width) * scale), h = Int(Float(box.height) * scale)
            for heading in stride(from: Float(0), to: 360, by: 60) {
                for u in [Float(0.1), 0.35, 0.6, 0.85] {
                    let image = renderer.image(CatFrame(pet, clip, at: u, heading: heading), width: w, height: h, scale: scale, origin: Vec2(Float(-box.minX), Float(-box.minY)) * scale)!
                    let d = image.dataProvider!.data! as Data, row = image.bytesPerRow
                    var edge = 0
                    func alpha(_ x: Int, _ y: Int) -> Int { Int(d[y * row + x * 4 + 3]) }
                    for x in 0..<w { edge = max(edge, alpha(x, 0), alpha(x, h - 1)) }
                    for y in 0..<h { edge = max(edge, alpha(0, y), alpha(w - 1, y)) }
                    #expect(edge < 40, "number \(i), \(pet.name): \(clip) at \(u) facing \(heading) touches the edge")
                }
            }
        }
    }

    @Test func everyoneFitsTheirFrameWhileTheyAreStretchedOut() throws {
        let renderer = try CatRenderer(), scale: Float = 16
        for (i, pet) in Self.everyone.enumerated() {
            for k in 0..<8 {
                let way = Vec2(cos(Float(k) * .pi / 4), sin(Float(k) * .pi / 4)), dt: Float = 1 / 120
                var cat = Cat(at: .zero), p = Vec2.zero
                cat.pet = pet
                cat.feel.stretch = Feel.stretches.upperBound
                for _ in 0..<30 { cat.step(dt, pointer: p) }
                cat.handle(.press(.left))
                for f in 0..<100 {
                    p += way * 5000 * dt
                    cat.step(dt, pointer: p)
                    guard [12, 24, 40, 60, 80, 99].contains(f) else { continue }
                    let box = cat.isLong ? cat.longBox : cat.box, w = Int(Float(box.width) * scale), h = Int(Float(box.height) * scale)
                    let image = renderer.image(cat.frame, width: w, height: h, scale: scale, origin: Vec2(Float(-box.minX), Float(-box.minY)) * scale)!
                    let d = image.dataProvider!.data! as Data, row = image.bytesPerRow
                    var edge = 0
                    func alpha(_ x: Int, _ y: Int) -> Int { Int(d[y * row + x * 4 + 3]) }
                    for x in 0..<w { edge = max(edge, alpha(x, 0), alpha(x, h - 1)) }
                    for y in 0..<h { edge = max(edge, alpha(0, y), alpha(w - 1, y)) }
                    #expect(edge < 40, "number \(i), \(pet.name): frame \(f) toward \(k * 45) degrees touches the edge, long: \(cat.isLong)")
                }
            }
        }
    }

    @Test func everyoneFitsTheirFrameWhileTheyJumpAndReach() throws {
        let renderer = try CatRenderer(), scale: Float = 16
        for (i, pet) in Self.everyone.enumerated() {
            for k in 0..<12 {
                var w = Walkthrough(), n = 0
                w.cat.pet = pet
                w.cat.feel.chase = Feel.chases.upperBound
                w.wait(0.3)
                let look: (Cat) -> Void = { cat in
                    n += 1
                    guard cat.chase.lunge != nil && n % 4 == 0 || cat.clip.isSwat && n % 6 == 0 else { return }
                    let box = cat.isLong ? cat.longBox : cat.box, w = Int(Float(box.width) * scale), h = Int(Float(box.height) * scale)
                    let image = renderer.image(cat.frame, width: w, height: h, scale: scale, origin: Vec2(Float(-box.minX), Float(-box.minY)) * scale)!
                    let d = image.dataProvider!.data! as Data, row = image.bytesPerRow
                    var edge = 0
                    func alpha(_ x: Int, _ y: Int) -> Int { Int(d[y * row + x * 4 + 3]) }
                    for x in 0..<w { edge = max(edge, alpha(x, 0), alpha(x, h - 1)) }
                    for y in 0..<h { edge = max(edge, alpha(0, y), alpha(w - 1, y)) }
                    #expect(edge < 40, "number \(i), \(pet.name): \(cat.clip) toward \(k * 30) degrees touches the edge, long: \(cat.isLong), jump \(cat.chase.lunge?.progress ?? -9)")
                }
                let end = w.flick(900, toward: Float(k) * 30, every: look)
                w.wait(0.25, at: end, every: look)
                w.cat.handle(.press(k % 2 == 0 ? .left : .both))
                w.cat.handle(.release)
                w.wait(0.4, at: end, every: look)
            }
        }
    }

    @Test(arguments: [Clip.idle, .run, .sit, .sleep, .right]) func everyonesOutlineMatchesTheirPicture(clip: Clip) throws {
        let renderer = try CatRenderer(), scale: Float = 32, side = 224, origin = Vec2(100, 140)
        for (i, pet) in Self.everyone.enumerated() {
            for heading in stride(from: Float(20), to: 360, by: 72) {
                let frame = CatFrame(pet, clip, at: 0.3, heading: heading), outline = frame.silhouette, image = renderer.image(frame, width: side, height: side, scale: scale, origin: origin)!
                let d = image.dataProvider!.data! as Data, row = image.bytesPerRow
                let drawn = (0..<side * side).filter { d[($0 / side) * row + ($0 % side) * 4 + 3] > 150 }.map { (Vec2(Float($0 % side) + 0.5, Float($0 / side) + 0.5) - origin) / scale }
                for k in 0..<12 {
                    let n = Vec2(cos(radians(Float(k) * 30)), sin(radians(Float(k) * 30))), real = drawn.map { simd_dot($0, n) }.max()!
                    #expect(abs(outline.reach(n) - real) < 0.14, "number \(i), \(pet.name): \(clip) facing \(heading), toward \(k * 30): drawn up to \(real), expected \(outline.reach(n))")
                }
            }
        }
    }

    @Test(arguments: Clip.allCases.filter { clip in (0...50).contains { Effects.visible(in: clip, at: Float($0) / 50) } }) func bubblesAndStarsStayInTheirArea(clip: Clip) {
        let box = Effects.bounds(of: clip), scale: CGFloat = 20, margin: CGFloat = 40
        let w = Int(box.width * scale + margin * 2), h = Int(box.height * scale + margin * 2)
        for pet in Self.everyone {
            for heading in stride(from: Float(0), to: 360, by: 90) {
                for i in 0...20 {
                    let c = CGContext.canvas(width: w, height: h)!
                    c.translateBy(x: margin - box.minX * scale, y: margin - box.minY * scale)
                    c.scaleBy(x: scale, y: scale)
                    Effects.draw(clip, at: Float(i) / 20, on: CatFrame(pet, clip, at: Float(i) / 20, heading: heading), in: c)
                    let image = c.makeImage()!, d = image.dataProvider!.data! as Data, row = image.bytesPerRow, m = Int(margin) - 1
                    let outside = (0..<h).contains { y in (0..<w).contains { x in (x < m || y < m || x >= w - m || y >= h - m) && d[y * row + x * 4 + 3] > 20 } }
                    #expect(!outside, "\(pet.name): \(clip) at \(Float(i) / 20) facing \(heading)")
                }
            }
        }
    }
}
