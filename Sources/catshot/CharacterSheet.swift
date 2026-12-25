import AppKit
import CatKit

/// Everything one character does on a single picture: every animation from the front and from behind, on light and on dark, and as large as it is next to the pointer.
enum CharacterSheet {
    private static let moments: [(clip: Clip, u: Float, heading: Float)] = [
        (.idle, 0, 135), (.idle, 0.3, 45), (.idle, 0, 180), (.idle, 0, -90), (.walk, 0.1, 160), (.run, 0.2, 20),
        (.sit, 0.2, 135), (.sleep, 0.3, 135), (.wake, 0.55, 135), (.loading, 0.3, 45), (.left, 0.27, 135), (.right, 0.27, 45),
        (.both, 0.25, 135), (.stretch, 0.2, 180), (.meow, 0.42, 120), (.purr, 0.18, 90), (.roll, 0.13, 135), (.spin, 0.74, 100),
    ]

    static func draw(_ pet: Pet, _ renderer: CatRenderer) -> CGImage? {
        let cell = 300, columns = 6, rows = moments.count / columns, strip = 130, w = cell * columns, h = cell * rows + strip
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let light = CGColor(srgbRed: 0.93, green: 0.93, blue: 0.925, alpha: 1), dark = CGColor(srgbRed: 0.16, green: 0.16, blue: 0.17, alpha: 1)
        for (i, moment) in moments.enumerated() {
            let column = i % columns, row = i / columns, at = CGRect(x: column * cell, y: h - (row + 1) * cell, width: cell, height: cell)
            c.setFillColor((column + row) % 2 == 0 ? light : dark)
            c.fill(at)
            if let picture = renderer.portrait(moment.clip, at: moment.u, heading: moment.heading, pet: pet, width: cell, height: cell, scale: 76, origin: Vec2(160, 246)) { c.draw(picture, in: at) }
        }
        // As on a Retina screen at 100%.
        c.setFillColor(light)
        c.fill(CGRect(x: 0, y: 0, width: w, height: strip))
        for i in 0..<10 {
            let moment = moments[i], at = CGRect(x: 180 * i, y: 0, width: 180, height: strip)
            if let picture = renderer.portrait(moment.clip, at: moment.u, heading: moment.heading, pet: pet, width: 180, height: strip, scale: 40.5, origin: Vec2(84, 108), effects: false) { c.draw(picture, in: at) }
        }
        return c.makeImage()
    }
}
