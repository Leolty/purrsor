import CatKit
import CoreGraphics
import IOSurface

/// A canvas that Core Animation can show without copying it. Three pages take turns, so that the one on screen is never drawn into.
final class Pages {
    let width: Int, height: Int
    private let pages: [(surface: IOSurface, context: CGContext)]
    private var turn = 0

    init?(width: Int, height: Int) {
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        self.width = width
        self.height = height
        pages = (0..<3).compactMap { _ in
            guard let s = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: 0x4247_5241 /* BGRA */]) else { return nil }
            IOSurfaceSetValue(unsafeBitCast(s, to: IOSurfaceRef.self), kIOSurfaceColorSpace, CGColorSpace.sRGB)
            let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            guard let c = CGContext(data: s.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow, space: space, bitmapInfo: info) else { return nil }
            c.translateBy(x: 0, y: CGFloat(height))
            c.scaleBy(x: 1, y: -1)
            return (s, c)
        }
        guard pages.count == 3 else { return nil }
    }

    /// Clears the next page, draws on it with y pointing down, and returns it for use as a layer's contents.
    func draw(_ body: (CGContext) -> Void) -> IOSurface {
        turn = (turn + 1) % pages.count
        let (surface, c) = pages[turn]
        surface.lock(options: [], seed: nil)
        c.clear(CGRect(x: 0, y: 0, width: width, height: height))
        c.saveGState()
        body(c)
        c.restoreGState()
        c.flush()
        surface.unlock(options: [], seed: nil)
        return surface
    }
}
