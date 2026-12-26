import CatKit
import CoreGraphics
import IOSurface
import Metal

/// A few pictures of the same size that take turns on screen.
///
/// Each page is a surface that this app and the window server share, so showing one costs next to nothing: there is no copy, and no waiting for a drawable to become available. (With CAMetalLayer the app spent up to 10 ms of a frame waiting.)
/// In return, the app has to make sure that it never draws on a page that is still on screen.
///
/// Use it from one thread at a time.
final class Pages: @unchecked Sendable {
    private struct Page { let surface: IOSurface, texture: MTLTexture?, context: CGContext? }

    let width: Int, height: Int
    private let device: MTLDevice?
    private var pages: [Page] = []
    private var turn = 0

    /// - Parameter device: the GPU that will draw the pages, or nil to draw them with Core Graphics.
    init(width: Int, height: Int, device: MTLDevice? = nil) {
        self.width = width
        self.height = height
        self.device = device
        pages = (0..<3).compactMap { _ in makePage() }
    }

    private func makePage() -> Page? {
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: 0x4247_5241 /* BGRA */]) else { return nil }
        let reference = unsafeBitCast(surface, to: IOSurfaceRef.self)
        IOSurfaceSetValue(reference, kIOSurfaceColorSpace, CGColorSpace.sRGB)
        if let device {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            d.usage = .renderTarget
            d.storageMode = device.hasUnifiedMemory ? .shared : .managed
            return device.makeTexture(descriptor: d, iosurface: reference, plane: 0).map { Page(surface: surface, texture: $0, context: nil) }
        }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let c = CGContext(data: surface.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: surface.bytesPerRow, space: space, bitmapInfo: info) else { return nil }
        c.translateBy(x: 0, y: CGFloat(height))
        c.scaleBy(x: 1, y: -1)
        return Page(surface: surface, texture: nil, context: c)
    }

    /// The page that has been off screen the longest. If all of them are still in use, the display is behind, and it is best to skip a picture.
    private func nextPage() -> Page? {
        for i in 0..<pages.count {
            let candidate = (turn + 1 + i) % pages.count
            if !pages[candidate].surface.isInUse { turn = candidate; return pages[candidate] }
        }
        guard pages.count < 6, let page = makePage() else { return nil }
        turn += 1
        pages.insert(page, at: turn)
        return page
    }

    /// Clears a page, draws on it with y pointing down, and returns it for use as a layer's contents.
    func draw(_ body: (CGContext) -> Void) -> IOSurface? {
        guard let page = nextPage(), let c = page.context else { return nil }
        page.surface.lock(options: [], seed: nil)
        c.clear(CGRect(x: 0, y: 0, width: width, height: height))
        c.saveGState()
        body(c)
        c.restoreGState()
        c.flush()
        page.surface.unlock(options: [], seed: nil)
        return page.surface
    }

    /// Draws a cat on a page and returns it for use as a layer's contents.
    func draw(_ cat: CatRenderer.Item, with renderer: CatRenderer) -> IOSurface? {
        guard let page = nextPage(), let texture = page.texture, let commands = renderer.queue.makeCommandBuffer() else { return nil }
        renderer.encode([cat], to: texture, in: commands)
        commands.commit()
        // Once the work is scheduled, the window server's own drawing is certain to come after it.
        commands.waitUntilScheduled()
        return page.surface
    }
}
