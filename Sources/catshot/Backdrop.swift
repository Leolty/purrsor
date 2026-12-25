import AppKit
import CatKit

/// The picture behind the icons in the disk image: the cat, on its way to the Applications folder.
enum Backdrop {
    static let size = CGSize(width: 600, height: 380)

    static func draw(_ renderer: CatRenderer, pixels: CGFloat) -> CGImage? {
        let w = Int(size.width * pixels), h = Int(size.height * pixels)
        guard let c = CGContext.canvas(width: w, height: h),
              let cat = renderer.portrait(.walk, at: 0.62, heading: 22, width: w, height: h, scale: 40.5 * Float(pixels), origin: Vec2(300, 214) * Float(pixels), effects: false) else { return nil }
        c.setFillColor(CGColor(srgbRed: 0.918, green: 0.918, blue: 0.910, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.saveGState()
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: 1, y: -1)
        c.draw(cat, in: CGRect(x: 0, y: 0, width: w, height: h))
        c.restoreGState()
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Drag the cat to your Applications folder", attributes: [.font: NSFont.systemFont(ofSize: 14 * pixels, weight: .medium), .foregroundColor: NSColor(white: 0.07, alpha: 0.62)]))
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        c.textPosition = CGPoint(x: (CGFloat(w) - CTLineGetBoundsWithOptions(line, []).width) / 2, y: 320 * pixels)
        CTLineDraw(line, c)
        return c.makeImage()
    }

    /// Writes one picture for ordinary screens and one for Retina screens.
    static func write(_ renderer: CatRenderer, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for scale in [1, 2] { try save(draw(renderer, pixels: CGFloat(scale)), to: folder.appendingPathComponent("background\(scale == 2 ? "@2x" : "").png")) }
    }
}
