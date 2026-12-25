import CoreGraphics
import Foundation

/// The hand-drawn capitals of the speech bubble. Drawn larger, they are also the project's name and its headlines.
///
/// Every letter is one unit high and consists of brush strokes, each a few points long.
package enum Lettering {
    typealias Glyph = (advance: CGFloat, strokes: [[(CGFloat, CGFloat)]])

    private static let letters: [Character: Glyph] = [
        "A": (0.98, [[(0, 1), (0.38, 0), (0.78, 1)], [(0.14, 0.66), (0.64, 0.62)]]),
        "B": (0.86, [[(0.08, 0.02), (0.06, 0.98)], [(0.04, 0.04), (0.46, 0.06), (0.58, 0.24), (0.42, 0.44), (0.1, 0.48), (0.52, 0.54), (0.64, 0.74), (0.48, 0.95), (0.04, 0.97)]]),
        "C": (0.92, [[(0.72, 0.16), (0.46, 0.02), (0.16, 0.18), (0.04, 0.54), (0.2, 0.9), (0.5, 0.98), (0.74, 0.82)]]),
        "D": (0.94, [[(0.08, 0.03), (0.06, 0.97)], [(0.02, 0.04), (0.42, 0.06), (0.7, 0.3), (0.72, 0.62), (0.5, 0.9), (0.04, 0.97)]]),
        "E": (0.86, [[(0.62, 0.03), (0.06, 0.08), (0.1, 0.95), (0.68, 0.9)], [(0.08, 0.5), (0.56, 0.46)]]),
        "F": (0.8, [[(0.62, 0.03), (0.06, 0.07), (0.08, 1)], [(0.07, 0.5), (0.52, 0.46)]]),
        "G": (0.96, [[(0.72, 0.16), (0.44, 0.02), (0.14, 0.2), (0.04, 0.56), (0.2, 0.9), (0.52, 0.98), (0.74, 0.8), (0.74, 0.56), (0.44, 0.56)]]),
        "H": (0.94, [[(0.06, 0), (0.08, 1)], [(0.7, 0), (0.68, 1)], [(0.08, 0.5), (0.68, 0.47)]]),
        "I": (0.34, [[(0.1, 0.02), (0.08, 0.98)]]),
        "J": (0.74, [[(0.5, 0.02), (0.52, 0.7), (0.36, 0.96), (0.12, 0.92), (0.02, 0.72)]]),
        "K": (0.88, [[(0.08, 0), (0.06, 1)], [(0.64, 0.02), (0.1, 0.54), (0.68, 0.98)]]),
        "L": (0.78, [[(0.1, 0), (0.06, 0.94), (0.62, 0.92)]]),
        "M": (1.12, [[(0, 1), (0.12, 0.02), (0.42, 0.62), (0.74, 0), (0.9, 1)]]),
        "N": (0.94, [[(0.04, 1), (0.08, 0.02), (0.66, 0.96), (0.7, 0)]]),
        "O": (1.02, [[(0.42, 0.02), (0.12, 0.2), (0.03, 0.55), (0.2, 0.92), (0.5, 0.98), (0.78, 0.75), (0.82, 0.35), (0.62, 0.06), (0.42, 0.02)]]),
        "P": (0.82, [[(0.1, 1), (0.08, 0.04), (0.48, 0.04), (0.64, 0.26), (0.5, 0.5), (0.1, 0.54)]]),
        "Q": (1.04, [[(0.42, 0.02), (0.12, 0.2), (0.03, 0.55), (0.2, 0.92), (0.5, 0.98), (0.78, 0.75), (0.82, 0.35), (0.62, 0.06), (0.42, 0.02)], [(0.54, 0.7), (0.88, 1.06)]]),
        "R": (0.88, [[(0.1, 1), (0.08, 0.04), (0.48, 0.04), (0.64, 0.26), (0.5, 0.48), (0.1, 0.54)], [(0.36, 0.53), (0.68, 0.99)]]),
        "S": (0.8, [[(0.6, 0.14), (0.36, 0.01), (0.1, 0.16), (0.16, 0.4), (0.5, 0.56), (0.62, 0.78), (0.4, 0.98), (0.04, 0.88)]]),
        "T": (0.88, [[(0, 0.05), (0.74, 0.02)], [(0.38, 0.04), (0.36, 1)]]),
        "U": (0.92, [[(0.06, 0), (0.08, 0.66), (0.26, 0.96), (0.5, 0.94), (0.68, 0.66), (0.7, 0)]]),
        "V": (0.9, [[(0.02, 0), (0.38, 0.98), (0.74, 0)]]),
        "W": (1.2, [[(0, 0.04), (0.22, 0.96), (0.5, 0.36), (0.76, 0.95), (1.02, 0)]]),
        "X": (0.86, [[(0.04, 0.02), (0.68, 0.98)], [(0.68, 0), (0.02, 1)]]),
        "Y": (0.86, [[(0.02, 0), (0.36, 0.48)], [(0.72, 0), (0.3, 1)]]),
        "Z": (0.86, [[(0.04, 0.06), (0.66, 0.03), (0.04, 0.95), (0.7, 0.94)]]),
        "!": (0.3, [[(0.2, -0.08), (0.1, 0.62)], [(0.05, 0.93), (0.06, 0.95)]]),
        "?": (0.7, [[(0.06, 0.2), (0.26, 0.01), (0.54, 0.1), (0.54, 0.34), (0.28, 0.5), (0.26, 0.66)], [(0.24, 0.93), (0.25, 0.95)]]),
        " ": (0.45, []),
    ]
    /// How far the letters of a word stand below their line, one after the other, because nobody writes perfectly straight.
    static let jitter: [CGFloat] = [0, 0.03, -0.02, 0.02, -0.05]

    static func glyphs(of word: String) -> [Glyph] { word.compactMap { letters[$0] } }
    /// Whether every letter of a word can be written.
    static func canWrite(_ word: String) -> Bool { word.allSatisfy { letters[$0] != nil } }

    /// The letters for the project page.
    static var web: String {
        let rows = letters.sorted { $0.key < $1.key }.map { key, glyph -> String in
            let strokes = glyph.strokes.map { "[" + $0.map { Web.list([Float($0.0), Float($0.1)]) }.joined(separator: ",") + "]" }
            return "\"\(key)\": [\(Web.number(Float(glyph.advance))), [\(strokes.joined(separator: ","))]]"
        }
        return "{ \(rows.joined(separator: ", ")) }"
    }

    /// The letters of a word in large, one path each and side by side. In the bubble the strokes are straight from point to point. At this size that would show, so they are curves here.
    package static func headline(_ word: String) -> [CGPath] {
        var x: CGFloat = 0
        return glyphs(of: word).enumerated().map { i, glyph in
            let path = CGMutablePath()
            for stroke in glyph.strokes { add(stroke.map { CGPoint(x: x + $0.0, y: $0.1 + jitter[i % jitter.count]) }, to: path) }
            x += glyph.advance
            return path
        }
    }

    /// Adds one stroke as a curve through its points. Where the brush turned sharply, the corner stays.
    private static func add(_ points: [CGPoint], to path: CGMutablePath) {
        guard let first = points.first, let last = points.last, points.count > 1 else { return }
        let n = points.count, isClosed = n > 3 && hypot(first.x - last.x, first.y - last.y) < 0.01
        func slope(_ i: Int) -> CGVector? {
            let isEnd = i == 0 || i == n - 1
            if isEnd, !isClosed { return nil }
            let a = i == 0 ? points[n - 2] : points[i - 1], b = i == n - 1 ? points[1] : points[i + 1], p = points[i]
            let u = CGVector(dx: p.x - a.x, dy: p.y - a.y), v = CGVector(dx: b.x - p.x, dy: b.y - p.y)
            let turn = abs(atan2(u.dx * v.dy - u.dy * v.dx, u.dx * v.dx + u.dy * v.dy))
            return !isEnd && turn > 1.45 ? nil : CGVector(dx: (b.x - a.x) / 6, dy: (b.y - a.y) / 6)
        }
        path.move(to: first)
        for i in 0..<n - 1 {
            let p = points[i], q = points[i + 1], straight = CGVector(dx: (q.x - p.x) * 0.3, dy: (q.y - p.y) * 0.3)
            let s = slope(i) ?? straight, t = slope(i + 1) ?? straight
            path.addCurve(to: q, control1: CGPoint(x: p.x + s.dx, y: p.y + s.dy), control2: CGPoint(x: q.x - t.dx, y: q.y - t.dy))
        }
    }
}
