import CatKit
import Foundation
import JavaScriptCore
import simd
import Testing

@testable import CatKit

/// The project page has its own translation of the cat, in docs/page/cat.js. It runs here next to the real one.
@Suite struct Page {
    private static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "docs/page")
    private struct Failure: Error, CustomStringConvertible { let description: String }

    /// The page's scripts in one piece, without anything to draw on.
    private static func browser(_ more: String) throws -> JSContext {
        let context = JSContext()!
        var source = "const structuredClone = x => JSON.parse(JSON.stringify(x));\n"
        for file in ["data.js", "cat.js"] {
            source += try String(contentsOf: folder.appending(path: file), encoding: .utf8)
                .replacingOccurrences(of: "(?m)^import .*$", with: "", options: .regularExpression)
                .replacingOccurrences(of: "(?m)^export ", with: "", options: .regularExpression)
        }
        context.evaluateScript(source + "\n" + more)
        if let error = context.exception { throw Failure(description: error.toString()) }
        return context
    }

    private static func numbers(_ context: JSContext, _ script: String) throws -> [Double] {
        let value = context.evaluateScript(script)
        if let error = context.exception { throw Failure(description: error.toString()) }
        return (value?.toArray() ?? []).map { ($0 as? NSNumber)?.doubleValue ?? .nan }
    }

    /// If this fails: swift run -c release catshot web docs/page/data.js
    @Test func hasTheNewestCat() throws {
        func split(_ s: String) -> (text: [String], numbers: [Double]) {
            // The last digits depend on the processor.
            let parts = s.split(whereSeparator: { "[](){},: \n".contains($0) })
            return (parts.filter { Double($0) == nil }.map(String.init), parts.compactMap { Double($0) })
        }
        let saved = split(try String(contentsOf: Self.folder.appending(path: "data.js"), encoding: .utf8)), now = split(Web.module())
        #expect(saved.text == now.text)
        try #require(saved.numbers.count == now.numbers.count)
        #expect(zip(saved.numbers, now.numbers).map { abs($0 - $1) }.max()! < 0.003)
    }

    /// Nothing here can compile a browser's shader, so this looks for anything that is still Metal.
    @Test func translatesTheWholeShader() {
        let shader = Web.shader(), left = ["return {", "constant ", "static ", "fragment ", "[[", "float2", "float3", "float4", "fmod", "saturate", "*U"].filter(shader.contains)
        #expect(left.isEmpty, "the browser doesn't know \(left)")
        #expect(shader.contains("void main()"))
    }

    @Test func drawsTheSameCat() throws {
        let page = try Self.browser("""
        const taste = { fur: [0.5, 0.52, 0.55], pattern: 'socks', eyes: [0.3, 0.7, 0.4], ears: 1.3, tail: 0.7, body: 1.1, eyeSize: 1.2, outline: 1.6 };
        const look = (pet, clip, u, heading) => Array.from(uniforms({ pose: pose(pet, clip, u), heading, pet, spinner: null }, 81, [200, 300]));
        """)
        var taste = Taste()
        taste.fur = Vec3(0.5, 0.52, 0.55); taste.pattern = .socks; taste.eyes = Vec3(0.3, 0.7, 0.4)
        taste.ears = 1.3; taste.tail = 0.7; taste.body = 1.1; taste.eyeSize = 1.2; taste.outline = 1.6
        for (i, pet) in Pet.all.enumerated() {
            for (someone, theirs) in [(pet, "pets[\(i)]"), (pet.with(taste), "dressed(pets[\(i)], taste)")] {
                for clip in Clip.allCases {
                    for (u, heading) in [(Float(0.1), Float(135)), (0.45, -70), (0.8, 20)] {
                        let mine = CatFrame(someone, clip, at: u, heading: heading).uniforms(scale: 81, origin: Vec2(200, 300)).flatMap { [$0.x, $0.y, $0.z, $0.w] }
                        let other = try Self.numbers(page, "look(\(theirs), '\(clip)', \(u), \(heading))")
                        try #require(other.count == mine.count)
                        let worst = zip(mine, other).map { abs(Double($0) - $1) }.enumerated().max { $0.element < $1.element }!
                        #expect(worst.element < 0.02, "\(pet.id) \(clip) at \(u): number \(worst.offset)")
                    }
                }
            }
        }
    }

    /// A hand that flicks, clicks, drags, creeps, scrolls, shakes and rests. Both cats see the same.
    ///
    /// They calculate with different precision, so a step of the clock must not add up to exactly the length of an animation.
    @Test func movesTheSameWay() throws {
        var track: [Vec2] = [], p = Vec2(700, 500)
        func rest(_ s: Float) { for _ in 0..<Int(s * 60) { track.append(p) } }
        func move(_ to: Vec2, _ s: Float) { let from = p, n = Int(s * 60); for i in 1...n { p = lerp(from, to, ease(Float(i) / Float(n))); track.append(p) } }
        rest(0.5); move(Vec2(700, 280), 0.2); rest(0.6); move(Vec2(1000, 420), 0.35); rest(1.8); move(Vec2(960, 440), 0.6); rest(0.5)
        move(Vec2(220, 640), 0.7); rest(2); move(Vec2(1180, 90), 0.5); rest(2.2); move(Vec2(1190, 780), 0.8); rest(7); move(Vec2(1100, 700), 0.4); rest(3)
        let grabs = track.count
        rest(0.2); move(Vec2(700, 640), 0.6); rest(0.3); move(Vec2(660, 300), 0.5); rest(0.4)
        let drops = track.count
        rest(2)
        let events: [Int: (Cat.Event, String)] = [
            grabs: (.press(.left), "'press', 'left'"), drops: (.release, "'release'"),
            44: (.press(.left), "'press', 'left'"), 50: (.release, "'release'"), 100: (.press(.right), "'press', 'right'"), 106: (.release, "'release'"), 300: (.scroll, "'scroll'"), 306: (.scroll, "'scroll'"),
            480: (.volume, "'volume'"), 600: (.shake(hard: false), "'shake', false"), 1130: (.loading(true), "'loading', true"), 1200: (.loading(false), "'loading', false"),
        ]
        let page = try Self.browser("""
        const track = [\(track.map { "[\($0.x), \($0.y)]" }.joined(separator: ","))], events = { \(events.map { "\($0): [\($1.1)]" }.joined(separator: ", ")) }, names = Object.keys(clips);
        const other = new Cat(track[0]);
        other.yard = { min: [0, 0], max: [1280, 800] };
        const seen = track.flatMap((p, i) => { if (events[i]) other.handle(...events[i]); other.step(0.0163, p); return [...other.position, other.heading, names.indexOf(other.clip), other.frame.pose[C.headU]]; });
        """)
        let seen = try Self.numbers(page, "seen")
        try #require(seen.count == track.count * 5)
        var cat = Cat(at: track[0]), places: [Float] = [], turns: [Float] = [], agreed = 0
        cat.yard = (Vec2(0, 0), Vec2(1280, 800))
        for (i, p) in track.enumerated() {
            if let event = events[i] { cat.handle(event.0) }
            cat.step(0.0163, pointer: p)
            let other = seen[(i * 5)..<(i * 5 + 5)].map { Float($0) }
            places.append(simd_distance(cat.position, Vec2(other[0], other[1])))
            turns.append(abs(wrapDegrees(cat.heading - other[2])))
            if Clip.allCases[Int(other[3])] == cat.clip { agreed += 1 }
        }
        if ProcessInfo.processInfo.environment["CAT_TALK"] != nil {
            for i in 0..<track.count where places[i] > 0.5 || turns[i] > 2 { print(i, String(format: "%.2f %.1f", places[i], turns[i]), track[i], seen[i * 5], seen[i * 5 + 1], seen[i * 5 + 2], Clip.allCases[Int(seen[i * 5 + 3])]) }
            print("worst", places.max()!, "at", places.firstIndex(of: places.max()!)!, "turn", turns.max()!, "at", turns.firstIndex(of: turns.max()!)!, "agreed", agreed, "of", track.count)
        }
        #expect(places.max()! < 1)
        #expect(turns.max()! < 4)
        #expect(agreed > track.count - 8)
    }
}
