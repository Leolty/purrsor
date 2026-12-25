import Foundation
import simd

/// The cat for a browser: its poses, sizes and colors as numbers, and its shader in the browser's language.
///
/// `catshot web` writes this to docs/page/data.js, and docs/page/cat.js does the rest. The project page therefore always shows the cat of the app. The tests compare the two.
package enum Web {
    /// The contents of docs/page/data.js.
    package static func module() -> String {
        var tables: [String] = [], pets: [String] = []
        for pet in Pet.all {
            let table = moves(of: pet)
            if !tables.contains(table) { tables.append(table) }
            pets.append(describe(pet, moves: tables.firstIndex(of: table) ?? 0))
        }
        let slots = Slot.allCases.filter { $0 != .count }.map { "\($0): \($0.rawValue)" }
        let clips = Clip.allCases.map { "\($0): { title: \"\($0.title)\", duration: \(number($0.duration)), loops: \($0.loops) }" }
        let ranges = Taste.Size.allCases.map { "\($0): [\(number($0.range.lowerBound)), \(number($0.range.upperBound))]" }
        return """
        // Written by `swift run -c release catshot web`. Changes belong into the Swift sources.
        export const data = {
        channels: [\(Channel.allCases.map { "\"\($0)\"" }.joined(separator: ", "))],
        slots: { \(slots.joined(separator: ", ")) },
        clips: {
        \(clips.joined(separator: ",\n"))
        },
        ranges: { \(ranges.joined(separator: ", ")) },
        pets: [
        \(pets.joined(separator: ",\n"))
        ],
        berth: \(Berth.of(.black).web),
        letters: \(Effects.web),
        moves: [
        \(tables.joined(separator: ",\n"))
        ],
        shader: `\(shader())`
        };

        """
    }

    // MARK: Numbers

    static func number(_ x: Float) -> String {
        guard x.isFinite else { return "0" }
        var s = String(format: "%.4f", x)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s == "-0" ? "0" : s
    }
    static func list(_ values: some Sequence<Float>) -> String { "[" + values.map(number).joined(separator: ",") + "]" }
    static func list(_ v: Vec2) -> String { list([v.x, v.y]) }
    static func list(_ v: Vec3) -> String { list([v.x, v.y, v.z]) }
    static func list(_ v: Vec4) -> String { list([v.x, v.y, v.z, v.w]) }

    private static func describe(_ pet: Pet, moves: Int) -> String {
        let l = pet.look, b = pet.build
        let patches = l.patches.map { "{ part: \(Int($0.part.rawValue)), at: \(list($0.at)), size: \(list($0.size)), color: \(list($0.color)) }" }
        let eyes = "{ ring: \(list(l.eyes.ring)), inside: \(l.eyes.inside.map { list($0) } ?? "null"), lines: \(list(l.eyes.lines)), radius: \(number(l.eyes.radius)), at: \(list(l.eyes.at)) }"
        let look = "{ fur: \(list(l.fur)), pattern: \"\(l.pattern.rawValue)\", marks: \(list(l.marks)), patches: [\(patches.joined(separator: ", "))], folds: \(list(l.folds)), border: \(list(l.border)), outline: \(number(l.outline)), eyes: \(eyes), mouth: \(number(l.mouth)) }"
        let build = "{ skull: \(list(b.skull)), jaw: \(list(b.jaw)), jawAt: \(list(b.jawAt)), belly: \(list(b.belly)), earRoot: \(list(b.earRoot)), earTip: \(list(b.earTip)), earShape: \(list(b.earShape)), leg: \(list(b.leg)), limb: \(list(b.limb)), tail: \(list(b.tail)), tailLength: \(number(b.tailLength)), girth: \(number(b.girth)), headBlend: \(list(b.headBlend)), bodyBlend: \(list(b.bodyBlend)) }"
        return "{ id: \"\(pet.id)\", name: \"\(pet.name)\", word: \"\(pet.word)\", moves: \(moves), look: \(look), build: \(build) }"
    }

    /// Every animation as a row of poses. Values that stay the same all the time are written only once.
    private static func moves(of pet: Pet) -> String {
        let rows = Clip.allCases.map { clip -> String in
            let steps = Int(max(48, clip.duration * 90).rounded())
            let poses = (0...steps).map { pet.poses(clip, Float($0) / Float(steps)) }
            var moving: [String] = []
            for c in Channel.allCases where poses.contains(where: { abs($0[c] - poses[0][c]) > 0.00005 }) {
                moving.append("\(c.rawValue): \(list(poses.map { $0[c] }))")
            }
            return "\(clip): { steps: \(steps), still: \(list(Channel.allCases.map { poses[0][$0] })), moving: { \(moving.joined(separator: ", ")) } }"
        }
        return "{\n\(rows.joined(separator: ",\n"))\n}"
    }

    // MARK: Shader

    /// Metal and GLSL are close relatives. What differs is spelled out here; the block of numbers becomes a global array.
    package static func shader() -> String {
        var s = ShaderSource.standard
        if let start = s.range(of: "struct Raster"), let end = s.range(of: "// MARK: Shape") { s.removeSubrange(start.lowerBound..<end.lowerBound) }
        let changes: [(String, String)] = [
            (#"fragment float4 cat_fragment\([^\n]*\{"#, "vec4 cat_fragment(vec2 pixel) {"), (#"in\.position\.xy"#, "pixel"),
            (#"constant int "#, "const int "), (#"\bstatic "#, ""), (#"\batan2\("#, "atan("),
            // Pointers into the block: a whole block is left out, a part of it becomes the number of its first line.
            (#", constant float4 \*U"#, ""), (#"constant float4 \*L"#, "int L"), (#"\bL\[(\d)\]"#, "U[L + $1]"), (#", U \+ "#, ", "), (#", U\)"#, ")"),
            (#"return \{ (k\w+), ([^}]*) \};"#, "return Place($1, $2);"), (#"return \{ (dh[^}]*) \};"#, "return Place($1);"),
            (#"\bfloat([234])\b"#, "vec$1"),
        ]
        for (old, new) in changes { s = s.replacingOccurrences(of: old, with: new, options: .regularExpression) }
        let slots = Slot.allCases.filter { $0 != .count }.map { "#define S_\($0) \($0.rawValue)" }.joined(separator: "\n")
        return """
        #version 300 es
        precision highp float;
        precision highp int;
        uniform vec4 U[\(Slot.count.rawValue)];
        uniform float height;
        out vec4 result_;
        \(slots)
        \(s)
        void main() { result_ = cat_fragment(vec2(gl_FragCoord.x, height - gl_FragCoord.y)); }
        """
    }
}
