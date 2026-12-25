import CoreGraphics
import Foundation
import Metal
import simd
import Testing
@testable import CatKit

@Suite struct Clips {
    @Test(arguments: Clip.allCases) func everyPoseIsDrawable(clip: Clip) {
        for i in 0...200 {
            let p = clip.pose(at: Float(i) / 200), s = Skeleton(p)
            for c in Channel.allCases { #expect(p[c].isFinite) }
            for v in s.tail + s.legs.flatMap({ [$0.hip, $0.knee, $0.foot, $0.toe] }) + [s.head, s.chest, s.pelvis] { #expect(simd_length(v) < 4) }
        }
    }

    @Test(arguments: Clip.allCases.filter { $0.loops && $0 != .purr }) func loopsMeetTheirBeginning(clip: Clip) {
        let a = clip.pose(at: 0), b = clip.pose(at: 0.9999)
        for c in Channel.allCases where c != .pitch { #expect(abs(a[c] - b[c]) < 0.6, "\(c)") }
        #expect(abs(wrapDegrees(a[.pitch] - b[.pitch])) < 0.6)
    }

    @Test func leftAndRightMirrorEachOther() {
        let r = Clip.right.pose(at: 0.44)
        #expect(Clip.left.pose(at: 0.44) == r.mirrored)
        #expect(r.mirrored.mirrored == r)
    }
}

@Suite struct Springs {
    @Test func settlesWithoutOvershoot() {
        var s = Spring(0), top: Float = 0
        for _ in 0..<240 { s.step(to: 1, omega: 20, dt: 1 / 120); top = max(top, s.x) }
        #expect(abs(s.x - 1) < 1e-3 && top <= 1.0005)
    }

    @Test func anglesTakeTheShortWay() {
        #expect(wrapDegrees(350) == -10)
        #expect(wrapDegrees(-190) == 170)
        var s = Spring(170)
        s.stepAngle(to: -170, omega: 20, dt: 0.05)
        #expect(s.x > 170 || s.x < -170)
    }
}

@Suite struct YarnBall {
    func ball() -> Yarn { Yarn(at: Vec2(300, 300), bounds: Vec4(0, 0, 1000, 800)) }

    @Test func staysExactlyUnderThePointer() {
        var y = ball()
        y.grab(at: Vec2(305, 295))
        for i in 1...60 {
            let p = Vec2(305 + Float(i) * 7, 295 + Float(i) * 3)
            y.drag(to: p)
            #expect(simd_distance(y.position, p + Vec2(-5, 5)) < 0.01)
            y.step(1 / 120)
        }
    }

    @Test func fliesOnWhenThrownAndComesToRestInside() {
        var y = ball()
        y.grab(at: Vec2(300, 300))
        for i in 1...12 { y.step(1 / 120); y.drag(to: Vec2(300 + Float(i) * 10, 300)) }
        y.release()
        #expect(abs(y.velocity.x - 1200) < 150)
        for _ in 0..<1200 { y.step(1 / 120); #expect(y.position.x >= Yarn.radius && y.position.x <= 1000 - Yarn.radius) }
        #expect(!y.isMoving)
    }

    @Test func lettingGoWithoutMovingLeavesItWhereItIs() {
        var y = ball()
        y.grab(at: Vec2(300, 300))
        for _ in 0..<30 { y.step(1 / 120); y.drag(to: Vec2(300, 300)) }
        y.release()
        #expect(y.velocity == .zero)
    }
}

@Suite struct Sounds {
    /// The pitch around a moment, from how well the sound matches itself a little later.
    func pitch(of x: [Float], at moment: Double) -> Double {
        let start = Int(Double(x.count) * moment), lags = Array(40...130)
        var match: [Float] = []
        for lag in lags {
            var sum: Float = 0
            for i in start..<start + 1200 { sum += x[i] * x[i + lag] }
            match.append(sum)
        }
        // The first strong match: later ones are whole multiples of the same period.
        let strong: Float = 0.85 * match.max()!
        for i in 1..<match.count - 1 where match[i] > strong && match[i] >= match[i - 1] && match[i] >= match[i + 1] {
            return Double(Voice.sampleRate) / Double(lags[i])
        }
        return 0
    }

    @Test func meowRisesThenFalls() {
        let x = Voice.meow(seed: 3), seconds = Double(x.count) / Double(Voice.sampleRate)
        #expect(seconds > 0.5 && seconds < 0.8)
        let loudest = x.map(abs).max()!
        #expect(loudest <= 0.81)
        let start = pitch(of: x, at: 0.08), top = pitch(of: x, at: 0.30), end = pitch(of: x, at: 0.85)
        #expect(top > start * 1.15, "\(start) \(top)")
        #expect(top > end * 1.25, "\(top) \(end)")
        #expect(top > 600 && top < 1000)
    }

    @Test func soundsEndInSilence() {
        for x in [Voice.meow(), Voice.purr()] {
            let first = abs(x.first!), last = abs(x.last!)
            #expect(first < 0.01)
            #expect(last < 0.01)
        }
    }

    @Test func wavHeaderIsRight() {
        let d = Voice.wav([0, 0.5, -0.5])
        #expect(d.count == 50)
        #expect(String(decoding: d.prefix(4), as: UTF8.self) == "RIFF" && String(decoding: d[8..<12], as: UTF8.self) == "WAVE")
    }
}

/// These need a GPU, which some build servers do not have.
@Suite(.enabled(if: CatRenderer.preferredDevice() != nil)) struct Drawing {
    /// Counts pixels that match in a drawing of the cat.
    func count(_ image: CGImage, where match: (_ r: Int, _ g: Int, _ b: Int, _ a: Int) -> Bool) -> Int {
        let d = image.dataProvider!.data! as Data
        var found = 0
        for i in stride(from: 0, to: d.count, by: 4) {
            let b = Int(d[i]), g = Int(d[i + 1]), r = Int(d[i + 2]), a = Int(d[i + 3])
            if match(r, g, b, a) { found += 1 }
        }
        return found
    }

    @Test func drawsABlackCatWithAmberEyesAndALightOutline() throws {
        let image = try CatRenderer().image(CatFrame(pose: Clip.idle.pose(at: 0)), width: 300, height: 300, scale: 80, origin: Vec2(150, 230))!
        #expect(count(image) { r, g, b, a in a == 255 && r < 12 && g < 12 && b < 12 } > 6_000)
        #expect(count(image) { r, g, b, a in r > 200 && g > 150 && b < 90 } > 80)
        #expect(count(image) { r, g, b, a in r > 235 && g > 235 && b > 235 } > 1_200)
        #expect(count(image) { _, _, _, a in a == 0 } > 20_000)
    }

    @Test func leavesEverythingOutsideItsAreaTransparent() throws {
        let area = MTLScissorRect(x: 50, y: 40, width: 200, height: 220)
        let image = try CatRenderer().image(CatFrame(pose: Clip.idle.pose(at: 0)), width: 300, height: 300, scale: 80, origin: Vec2(150, 230), area: area)!
        let clear = count(image) { _, _, _, a in a == 0 }
        #expect(clear >= 300 * 300 - 200 * 220)
        #expect(count(image) { _, _, _, a in a == 255 } > 6_000)
    }

    @Test func drawsAnOrangeCat() throws {
        let image = try CatRenderer().image(CatFrame(pose: Clip.idle.pose(at: 0), coat: .orange), width: 300, height: 300, scale: 80, origin: Vec2(150, 230))!
        #expect(count(image) { r, g, b, a in a == 255 && r > 215 && g > 120 && g < 160 && b < 70 } > 4_000)
    }

    @Test func theClearanceMatchesThePicture() throws {
        // `Cat.clearance` keeps the cat off the pointer without looking at pictures, so it has to agree with what the cat really looks like.
        let renderer = try CatRenderer(), scale: Float = 40, side = 220, origin = Vec2(110, 130)
        for (clip, running) in [(Clip.run, Float(1)), (.walk, 0), (.idle, 0)] {
            for k in 0..<16 {
                let toward = Float(k) * 22.5, dir = Vec2(cos(radians(toward)), sin(radians(toward)))
                // Standing, it turns its face to the viewer as far as it can.
                let heading = running == 0 && toward <= 180 ? clamp(toward, 45, 135) : toward
                var reach: Float = 0
                for i in 0..<8 {
                    let image = renderer.image(CatFrame(pose: clip.pose(at: Float(i) / 8), heading: heading), width: side, height: side, scale: scale, origin: origin)!, d = image.dataProvider!.data! as Data
                    for r in 0..<100 {
                        let p = origin + dir * Float(r), x = Int(p.x.rounded()), y = Int(p.y.rounded())
                        if x >= 0, y >= 0, x < side, y < side, d[(y * side + x) * 4 + 3] > 150 { reach = max(reach, Float(r) / scale) }
                    }
                }
                let room = Cat.clearance(dir, running: running)
                #expect(room > reach - 0.05, "\(clip) toward \(toward): reaches \(reach), but leaves only \(room)")
                #expect(room < reach + 0.5, "\(clip) toward \(toward): reaches \(reach), but keeps away \(room)")
            }
        }
    }

    @Test func theDotIsCenteredAndVisibleOnAnyBackground() {
        let c = CGContext.canvas(width: 80, height: 80)!
        c.translateBy(x: 40, y: 40)
        c.scaleBy(x: 4, y: 4)
        Laser.draw(in: c)
        let d = c.makeImage()!.dataProvider!.data! as Data, row = c.bytesPerRow
        func at(_ x: Int, _ y: Int) -> (r: Int, g: Int, a: Int) { let i = y * row + x * 4; return (Int(d[i + 2]), Int(d[i + 1]), Int(d[i + 3])) }
        #expect(at(40, 40).r > 240 && at(40, 40).g < 60 && at(40, 40).a == 255)
        #expect(at(40 + 18, 40).g > 230 && at(40 - 19, 40).g > 230 && at(40, 40 + 18).g > 230 && at(40, 40 - 19).g > 230, "a pale outline all around")
        #expect(at(0, 40).a == 0 && at(79, 40).a == 0 && at(40, 0).a == 0 && at(40, 79).a == 0, "nothing is cut off")
    }

    @Test(arguments: Clip.allCases) func theCatFitsItsFrame(clip: Clip) throws {
        // The app draws into a box of this size, so nothing may touch its edges.
        let renderer = try CatRenderer(), box = CatFrame.box, scale: Float = 24
        let w = Int(Float(box.width) * scale), h = Int(Float(box.height) * scale)
        for heading in stride(from: Float(0), to: 360, by: 90) {
            for u in [Float(0.1), 0.35, 0.6, 0.85] {
                let image = renderer.image(CatFrame(pose: clip.pose(at: u), heading: heading), width: w, height: h, scale: scale, origin: Vec2(Float(-box.minX), Float(-box.minY)) * scale)!
                let d = image.dataProvider!.data! as Data
                var edge = 0
                func alpha(_ x: Int, _ y: Int) -> Int { Int(d[(y * w + x) * 4 + 3]) }
                for x in 0..<w { edge = max(edge, alpha(x, 0), alpha(x, h - 1)) }
                for y in 0..<h { edge = max(edge, alpha(0, y), alpha(w - 1, y)) }
                #expect(edge < 40, "\(clip) at \(u) facing \(heading) touches the edge")
            }
        }
    }
}
