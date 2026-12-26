import AVFoundation
import CoreGraphics
import Foundation
import Metal
import simd
import SoundAnalysis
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
    /// What is in an audio file.
    private func samples(_ file: Data) throws -> [Float] {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        try file.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let audio = try AVAudioFile(forReading: url), buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length))!
        #expect(audio.processingFormat.sampleRate == Double(Voice.sampleRate) && audio.processingFormat.channelCount == 1)
        try audio.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    @Test func mixHasEveryVoice() {
        #expect(Voice.meows(.mix).count == 3)
        #expect(Set(Voice.meows(.mix)) == Set([Voice.Kind.meow, .mrow, .mew].flatMap(Voice.meows)))
    }

    @Test func meowsAreShortAndEquallyLoud() throws {
        let all = try Voice.meows(.mix).map(samples)
        var levels: [Float] = []
        for x in all {
            let seconds = Double(x.count) / Double(Voice.sampleRate), window = Voice.sampleRate / 7
            #expect(seconds > 0.45 && seconds < 0.95)
            #expect(x.map(abs).max()! < 1, "nothing is cut off")
            #expect(x.prefix(4410).map(abs).max()! > 0.02, "it starts right away")
            levels.append(stride(from: 0, to: x.count - window, by: 441).map { i in (x[i..<i + window].reduce(0) { $0 + $1 * $1 } / Float(window)).squareRoot() }.max()!)
        }
        #expect(levels.max()! / levels.min()! < 1.5, "\(levels)")
    }

    /// What macOS hears in a sound, with half a second of silence around it, and how sure it is.
    private func heard(_ x: [Float]) throws -> [String: Double] {
        final class Ear: NSObject, SNResultsObserving {
            var best: [String: Double] = [:]
            func request(_ request: SNRequest, didProduce result: SNResult) {
                for c in (result as? SNClassificationResult)?.classifications ?? [] { best[c.identifier] = max(best[c.identifier] ?? 0, c.confidence) }
            }
        }
        let quiet = [Float](repeating: 0, count: Voice.sampleRate / 2), all = quiet + x + quiet
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(Voice.sampleRate), channels: 1)!, buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(all.count))!
        buffer.frameLength = buffer.frameCapacity
        for i in all.indices { buffer.floatChannelData![0][i] = all[i] }
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1), ear = Ear(), analyzer = SNAudioStreamAnalyzer(format: format)
        request.windowDuration = CMTime(seconds: 1, preferredTimescale: 48_000)
        request.overlapFactor = 0.75
        try analyzer.add(request, withObserver: ear)
        analyzer.analyze(buffer, atAudioFramePosition: 0)
        analyzer.completeAnalysis()
        return ear.best
    }

    @Test(arguments: Voice.Purr.allCases) func purrsLikeACat(kind: Voice.Purr) throws {
        let x = try samples(Voice.purr(kind)), seconds = Double(x.count) / Double(Voice.sampleRate)
        #expect(seconds > 1.2 && seconds < Double(Clip.purr.duration), "it is over before the cat stops")
        #expect(x.map(abs).max()! < 1, "nothing is cut off")
        let all = try heard(x), top = all.max { $0.value < $1.value }?.key ?? "nothing"
        #expect(all["cat_purr"] ?? 0 > 0.5, "sounds like \(top)")
    }

    @Test func soundsEndInSilence() throws {
        for x in try (Voice.meows(.mix) + Voice.Purr.allCases.map(Voice.purr)).map(samples) {
            #expect(abs(x.first!) < 0.01)
            #expect(abs(x.last!) < 0.01)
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
        let image = try CatRenderer().image(CatFrame(.orange, .idle, at: 0), width: 300, height: 300, scale: 80, origin: Vec2(150, 230))!
        #expect(count(image) { r, g, b, a in a == 255 && r > 215 && g > 120 && g < 160 && b < 70 } > 4_000)
    }

    @Test(arguments: [Clip.idle, .walk, .run, .sit, .sleep]) func theOutlineMatchesThePicture(clip: Clip) throws {
        // The cat keeps its distance without looking at pictures, so the outline it goes by has to agree with what is really drawn.
        let renderer = try CatRenderer(), scale: Float = 40, side = 220, origin = Vec2(110, 130)
        for heading in stride(from: Float(0), to: 360, by: 45) {
            let frame = CatFrame(pose: clip.pose(at: 0.3), heading: heading), outline = frame.silhouette
            let d = renderer.image(frame, width: side, height: side, scale: scale, origin: origin)!.dataProvider!.data! as Data
            let drawn = (0..<side * side).filter { d[$0 * 4 + 3] > 150 }.map { (Vec2(Float($0 % side) + 0.5, Float($0 / side) + 0.5) - origin) / scale }
            for k in 0..<18 {
                let n = Vec2(cos(radians(Float(k) * 20)), sin(radians(Float(k) * 20))), real = drawn.map { simd_dot($0, n) }.max()!
                #expect(abs(outline.reach(n) - real) < 0.12, "\(clip) facing \(heading), toward \(k * 20): drawn up to \(real), expected \(outline.reach(n))")
            }
        }
    }

    @Test(arguments: Laser.Edge.allCases, [Vec3?.none, Vec3(repeating: 1), Vec3(0.24, 0.55, 1)]) func anyEdgeLeavesTheColorInTheMiddle(style: Laser.Edge, edge: Vec3?) {
        for color in Self.marks { for shape in [Laser.Shape.dot, .target, .beam] {
            var laser = Laser(color)
            laser.edgeStyle = style; laser.edgeColor = edge
            laser.jump(to: shape)
            let contrast: Float = simd_reduce_add(simd_abs(laser.ink - laser.rim))
            #expect(contrast > 0.6, "the outline sets it off")
            let side = Int(Laser.reach) * 8, c = CGContext.canvas(width: side, height: side)!
            c.translateBy(x: CGFloat(side / 2), y: CGFloat(side / 2))
            c.scaleBy(x: 4, y: 4)
            laser.draw(in: c)
            let d = c.makeImage()!.dataProvider!.data! as Data, i = side / 2 * c.bytesPerRow + side / 2 * 4
            let seen = Vec3(Float(d[i + 2]), Float(d[i + 1]), Float(d[i])) / 255, off: Float = simd_reduce_max(simd_abs(seen - color))
            #expect(off < 0.03)
            let row = c.bytesPerRow, last = side - 1
            for k in 0..<side {
                let border: [Int] = [k * 4, last * row + k * 4, k * row, k * row + last * 4]
                for j in border { #expect(d[j + 3] < 6, "a soft edge isn't cut off") }
            }
        } }
    }

    /// Amber, red, black, white and blue.
    static let marks = [Laser.amber, Vec3(1, 0.16, 0.13), Vec3(repeating: 0), Vec3(repeating: 1), Vec3(0.24, 0.55, 1)]

    @Test(arguments: [Laser.Shape.dot, .target, .beam], marks) func theMarkIsCenteredAndVisibleOnAnyBackground(shape: Laser.Shape, color: Vec3) {
        var laser = Laser(color)
        laser.jump(to: shape)
        let c = CGContext.canvas(width: 96, height: 96)!
        c.translateBy(x: 48, y: 48)
        c.scaleBy(x: 4, y: 4)
        laser.draw(in: c)
        let d = c.makeImage()!.dataProvider!.data! as Data, row = c.bytesPerRow
        func at(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int, a: Int) { let i = y * row + x * 4; return (Int(d[i + 2]), Int(d[i + 1]), Int(d[i]), Int(d[i + 3])) }
        func isClose(_ p: (r: Int, g: Int, b: Int, a: Int), _ c: Vec3) -> Bool { p.a == 255 && simd_reduce_max(simd_abs(Vec3(Float(p.r), Float(p.g), Float(p.b)) / 255 - c)) < 0.02 }
        #expect(isClose(at(48, 48), color), "its color is where a click lands, whatever the shape")
        for y in 0..<96 { for x in 0..<48 { #expect(abs(at(x, y).a - at(95 - x, y).a) < 12, "the same on both sides") } }
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            // On the way out from the middle, the last solid color is the pale outline.
            let way = (0..<48).map { at(48 + dx * $0, 48 + dy * $0) }, last = way.last { $0.a > 250 }
            #expect((last?.g ?? 0) > 200, "a pale outline towards \(dx), \(dy)")
            #expect(way.last!.a == 0, "nothing is cut off")
            // Next to the pale outline there has to be something that is much darker.
            let darkest = way.filter { $0.a > 250 }.map { 0.2126 * pow(Float($0.r) / 255, 2.2) + 0.7152 * pow(Float($0.g) / 255, 2.2) + 0.0722 * pow(Float($0.b) / 255, 2.2) }.min() ?? 1
            #expect((0.92 + 0.05) / (darkest + 0.05) > 2.5, "it stands out from its outline towards \(dx), \(dy)")
        }
    }

    @Test func theMarkChangesItsShapeQuicklyAndCalmly() {
        var laser = Laser(), frames = 0, before: Float = 0
        while laser.step(1 / 120, towards: .beam) {
            frames += 1
            #expect(laser[.beam] >= before && laser[.beam] - before < 0.2)
            before = laser[.beam]
        }
        #expect(laser[.beam] == 1 && laser[.dot] == 0)
        #expect(frames > 8 && frames < 40)
        let stillChanging = laser.step(1 / 120, towards: .beam)
        #expect(!stillChanging, "nothing to draw once it is done")
    }

    @Test func shapesOfTheMacTakeTheColorOfTheInk() {
        // A black square with a white frame and a green badge.
        let c = CGContext.canvas(width: 30, height: 30)!
        for (gray, inset) in [(CGFloat(1), CGFloat(4)), (0, 8)] { c.setFillColor(CGColor(gray: gray, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 30, height: 30).insetBy(dx: inset, dy: inset)) }
        c.setFillColor(CGColor(srgbRed: 0, green: 0.8, blue: 0.2, alpha: 1))
        c.fill(CGRect(x: 20, y: 20, width: 5, height: 5))
        let ink = Laser(Vec3(1, 0.16, 0.13)).ink, image = Laser.tinted(c.makeImage()!, ink)!, d = image.dataProvider!.data! as Data, row = image.bytesPerRow
        func at(_ x: Int, _ y: Int) -> [Int] { (0..<4).map { Int(d[y * row + x * 4 + $0]) } }  // blue, green, red, alpha
        #expect(at(15, 15)[2] > 250 && at(15, 15)[1] < 50 && at(15, 15)[0] < 45, "black turns red")
        #expect(at(5, 15).allSatisfy { $0 > 235 }, "white stays pale")
        #expect(at(22, 22)[1] > 190 && at(22, 22)[2] < 40, "colors stay")
        #expect(at(1, 1)[3] == 0)
        #expect(simd_reduce_max(Laser().ink) < 0.05, "with an amber dot they stay black")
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

@Suite struct Hiding {
    @Test func makesRoomForTyping() {
        var p = Presence(at: .zero, time: 0)
        p.pressedKey(at: 10, isShortcut: false)
        #expect(!p.isHidden(at: 10), "one key is not typing")
        p.pressedKey(at: 10.2, isShortcut: false)
        #expect(p.isHidden(at: 10.2))
        #expect(p.isHidden(at: 500), "until the mouse moves")
        p.moved(to: Vec2(2, 0), at: 501)
        #expect(p.isHidden(at: 501), "a shaking desk does not count")
        p.moved(to: Vec2(4, 0), at: 502)
        #expect(!p.isHidden(at: 502))
    }

    @Test func itDoesNotMatterWhatIsUnderThePointer() {
        // It used to depend on whether the pointer was over text, which made it look random.
        for blank in [false, true] {
            var p = Presence(at: Vec2(700, 3), time: 0)
            p.isBlank = blank
            p.pressedKey(at: 1, isShortcut: false)
            p.pressedKey(at: 1.1, isShortcut: false)
            #expect(p.isHidden(at: 1.1))
        }
    }

    @Test func shortcutsAndSlowKeysAreNotTyping() {
        var p = Presence(at: .zero, time: 0)
        for i in 0..<6 { p.pressedKey(at: 1 + Double(i) * 0.2, isShortcut: true) }
        p.pressedKey(at: 5, isShortcut: false)
        p.pressedKey(at: 8, isShortcut: false)
        p.pressedKey(at: 8.1, isShortcut: true)
        #expect(!p.isHidden(at: 9))
    }

    @Test func clickingAndScrollingBringItBack() {
        for event in [Cat.Event.press(.left), .scroll] {
            var p = Presence(at: .zero, time: 0)
            p.pressedKey(at: 1, isShortcut: false)
            p.pressedKey(at: 1.1, isShortcut: false)
            p.usedMouse(for: .volume, at: 1.2)
            #expect(p.isHidden(at: 1.2), "turning up the volume has nothing to do with the mouse")
            p.usedMouse(for: event, at: 1.3)
            #expect(!p.isHidden(at: 1.3))
        }
    }

    @Test func canStayWhileSomeoneTypes() {
        var p = Presence(at: .zero, time: 0)
        p.hidesWhileTyping = false
        p.pressedKey(at: 1, isShortcut: false)
        p.pressedKey(at: 1.1, isShortcut: false)
        #expect(!p.isHidden(at: 1.1))
    }

    @Test func leavesFilmsAndGamesAlone() {
        var p = Presence(at: .zero, time: 0)
        p.isWatching = true
        #expect(!p.isHidden(at: 2), "not at once")
        #expect(p.isHidden(at: 3.5))
        p.moved(to: Vec2(50, 0), at: 4)
        #expect(!p.isHidden(at: 4))
        p.isBlank = true
        #expect(p.isHidden(at: 4), "an app that wants no pointer gets none")
    }
}
