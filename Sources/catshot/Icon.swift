import AppKit
import CatKit
import SwiftUI

/// The app icon: the cat, sitting on an amber disc.
enum Icon {
    /// Draws the icon on Apple's grid, where a 1024 pixel canvas holds a rounded square of 824.
    static func draw(_ renderer: CatRenderer, side: Int) -> CGImage? {
        guard let c = CGContext.canvas(width: side, height: side), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let k = CGFloat(side) / 1024
        c.scaleBy(x: k, y: k)
        let square = CGRect(x: 100, y: 100, width: 824, height: 824)
        let tile = RoundedRectangle(cornerRadius: 186, style: .continuous).path(in: square).cgPath

        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 20 * k, color: CGColor(gray: 0, alpha: 0.28))
        c.addPath(tile)
        c.setFillColor(CGColor(srgbRed: 0.95, green: 0.95, blue: 0.94, alpha: 1))
        c.fillPath()
        c.restoreGState()

        c.addPath(tile)
        c.clip()
        let paper = CGGradient(colorSpace: space, colorComponents: [0.985, 0.985, 0.975, 1, 0.890, 0.890, 0.878, 1], locations: [0, 1], count: 2)!
        c.drawLinearGradient(paper, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
        c.setFillColor(CGColor(srgbRed: 0.898, green: 0.706, blue: 0.227, alpha: 1))
        c.fillEllipse(in: CGRect(x: 512 - 292, y: 512 - 292, width: 584, height: 584))

        // The cat is drawn at the final size, not scaled down, so that small icons keep a crisp outline.
        let scale = 268 * Float(k), origin = Vec2(512 - 34, 812) * Float(k)
        guard let cat = renderer.portrait(.sit, at: 0.05, heading: 118, width: side, height: side, scale: scale, origin: origin, effects: false) else { return nil }
        c.scaleBy(x: 1 / k, y: 1 / k)
        c.translateBy(x: 0, y: CGFloat(side))
        c.scaleBy(x: 1, y: -1)
        c.draw(cat, in: CGRect(x: 0, y: 0, width: side, height: side))
        return c.makeImage()
    }

    /// Writes every size that iconutil wants.
    static func write(_ renderer: CatRenderer, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                try save(draw(renderer, side: points * scale), to: folder.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
            }
        }
    }
}

func save(_ image: CGImage?, to file: URL) throws {
    guard let image, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: file)
}
