import CatKit
import CoreGraphics
import Foundation

/// Writes an animation as the parts that change from one frame to the next, for `scripts/pictures.sh` to put together.
///
/// The usual tools leave out changes that they think nobody sees. Behind a soft shadow, those add up to smudges.
final class Reel {
    private let folder: URL, milliseconds: Int
    private var last: Data?, frames: [(name: String, place: String, time: Int)] = []

    init(_ folder: URL, framesPerSecond: Int = 30) throws {
        self.folder = folder
        milliseconds = 1000 / framesPerSecond
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func add(_ image: CGImage?) throws {
        guard let image, let pixels = image.dataProvider?.data as Data? else { throw CocoaError(.fileWriteUnknown) }
        let part = last.map { changes(from: $0, to: pixels, image) } ?? CGRect(x: 0, y: 0, width: image.width, height: image.height)
        last = pixels
        guard !part.isEmpty else { frames[frames.count - 1].time += milliseconds; return }
        let name = String(format: "%04d", frames.count)
        try save(image.cropping(to: part), to: folder.appendingPathComponent(name + ".png"))
        frames.append((name, "+\(Int(part.minX))+\(Int(part.minY))+0-b", milliseconds))
    }

    /// Writes down where every part goes, and how long it stays.
    func finish() throws {
        try frames.map { "\($0.name) +\($0.time)\($0.place)\n" }.joined().write(to: folder.appendingPathComponent("frames.txt"), atomically: true, encoding: .utf8)
    }

    /// The box around all pixels that differ. It starts at even coordinates, because the format has no others.
    private func changes(from a: Data, to b: Data, _ image: CGImage) -> CGRect {
        var left = Int.max, right = -1, top = Int.max, bottom = -1
        a.withUnsafeBytes { a in
            b.withUnsafeBytes { b in
                for y in 0..<image.height {
                    let row = y * image.bytesPerRow, count = image.width * 4
                    guard memcmp(a.baseAddress! + row, b.baseAddress! + row, count) != 0 else { continue }
                    let p = (a.baseAddress! + row).assumingMemoryBound(to: UInt32.self), q = (b.baseAddress! + row).assumingMemoryBound(to: UInt32.self)
                    var first = 0, end = image.width - 1
                    while p[first] == q[first] { first += 1 }
                    while p[end] == q[end] { end -= 1 }
                    left = min(left, first); right = max(right, end); top = min(top, y); bottom = y
                }
            }
        }
        guard right >= 0 else { return .zero }
        left &= ~1; top &= ~1
        return CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    }
}
