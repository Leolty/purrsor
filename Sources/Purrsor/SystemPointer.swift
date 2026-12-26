import AppKit
import CatKit

/// Hides the real pointer while the cat stands in for it, and makes sure it always comes back.
///
/// macOS normally lets only the frontmost app hide the pointer. A window server property lifts that restriction without asking for any permission.
/// It is undocumented, so everything here is looked up at run time: if a future macOS drops it, the pointer simply stays visible next to the cat.
/// If this process ends for any reason, the window server restores the pointer by itself. If the main thread hangs, the watchdog below does.
final class SystemPointer: @unchecked Sendable {
    private typealias Connection = @convention(c) () -> UInt32
    private typealias SetProperty = @convention(c) (UInt32, UInt32, CFString, CFTypeRef) -> Int32
    private typealias Visible = @convention(c) () -> UInt32
    private typealias Seed = @convention(c) () -> Int32
    private typealias ReadScale = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32

    static func find<T>(_ name: String, as type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }  // -2 is RTLD_DEFAULT
    }

    private let visible = find("CGCursorIsVisible", as: Visible.self)
    private let seed = find("CGSCurrentCursorSeed", as: Seed.self)
    private let readScale = find("CGSGetCursorScale", as: ReadScale.self)
    private var connection: UInt32?
    private let lock = NSLock()
    private var wanted = false      // the app wants the pointer hidden
    private var hides = 0           // how many hides have to be undone
    private var lastBeat = CACurrentMediaTime()
    private var retryAfter: CFTimeInterval = 0
    private var watchdog: DispatchSourceTimer?

    /// Seconds without a frame after which the pointer is given back.
    static let patience: CFTimeInterval = 1.5

    init() {
        _ = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        connection = Self.find("CGSMainConnectionID", as: Connection.self)?()
        if let connection, let set = Self.find("CGSSetConnectionProperty", as: SetProperty.self) { _ = set(connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue) }
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
        timer.schedule(deadline: .now() + 1, repeating: 0.5, leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in self?.check() }
        timer.resume()
        watchdog = timer
    }

    deinit { watchdog?.cancel() }

    /// Call once per frame while the cat is on screen. Hides the pointer, and hides it again whenever macOS has brought it back.
    func keepHidden() {
        lock.withLock {
            let now = CACurrentMediaTime()
            lastBeat = now
            wanted = true
            guard hides == 0 || visible?() == 1, now > retryAfter else { return }
            CGDisplayHideCursor(CGMainDisplayID())
            hides += 1
            // If hiding has no effect there is no point in trying a hundred times a second.
            if visible?() == 1 { retryAfter = now + 1 }
        }
    }

    func show() {
        lock.withLock { wanted = false; restore() }
    }

    private func restore() {
        while hides > 0 { CGDisplayShowCursor(CGMainDisplayID()); hides -= 1 }
    }

    private func check() {
        lock.withLock { if wanted, hides > 0, CACurrentMediaTime() - lastBeat > Self.patience { restore() } }
    }

    // MARK: What the Mac's own pointer would look like

    /// One of the Mac's own shapes, in the colors of the mark that takes the pointer's place.
    struct Picture {
        let image: CGImage, size: CGSize, hotSpot: CGPoint
        /// How far it can be seen on either side of the spot where a click lands, in points.
        let width: CGFloat
    }

    enum Look {
        case arrow
        /// Over links and buttons.
        case hand
        /// Over text.
        case beam
        /// An app has asked for no pointer: a game, a film, or a page that draws one of its own.
        case nothing
        /// Anything else, such as a resize arrow.
        case picture(Picture)

        /// Tells special shapes apart. Nothing for the usual ones.
        var special: String? { if case .picture(let p) = self { "\(p.size) \(p.hotSpot)" } else { nil } }

        #if DEBUG
        var name: String { switch self { case .arrow: "arrow"; case .hand: "hand"; case .beam: "beam"; case .nothing: "nothing"; case .picture(let p): "picture \(Int(p.size.width))x\(Int(p.size.height))" } }
        #endif
    }

    private(set) var look = Look.arrow
    /// What the Mac's shapes are drawn with, instead of black and white.
    var colors = (ink: Laser().ink, rim: Laser().rim) { didSet { if colors != oldValue { lastSeed = -1 } } }
    /// How large the person wants their pointer, from the Mac's accessibility settings. 1 is normal.
    private(set) var size: CGFloat = 1
    private var lastSeed: Int32 = -1, lastLook: CFTimeInterval = 0, lastSize: CFTimeInterval = 0
    /// The Mac's shapes that have a counterpart, and one that is easily mistaken for them.
    private lazy var known: [(look: Look?, hotSpot: CGPoint, mask: [UInt8])] = {
        let all: [(Look?, NSCursor)] = [(.arrow, .arrow), (.hand, .pointingHand), (.beam, .iBeam), (nil, .openHand)]
        return all.compactMap { look, cursor in Self.outline(of: cursor.image).map { (look, cursor.hotSpot, $0) } }
    }()

    /// Looks at the Mac's pointer if it has changed. Returns true when it has.
    func update(now: CFTimeInterval) -> Bool {
        if now - lastSize > 2 { lastSize = now; readSize() }
        guard let seed, now - lastLook > 0.03 else { return false }
        let s = seed()
        guard s != lastSeed else { return false }
        lastSeed = s
        lastLook = now
        look = NSCursor.currentSystem.map(describe) ?? .arrow
        return true
    }

    private func readSize() {
        var scale: Float = 1
        guard let connection, readScale?(connection, &scale) == 0 else { return }
        size = CGFloat(clamp(scale, 1, 4))
    }

    #if DEBUG
    func rehearse(_ look: Look) { self.look = look }
    func rehearse(_ cursor: NSCursor) { look = describe(cursor) }
    #endif

    private func describe(_ cursor: NSCursor) -> Look {
        let image = cursor.image, size = image.size
        guard size.width > 1, size.height > 1, let mask = Self.outline(of: image) else { return .nothing }
        guard mask.contains(where: { $0 > 12 }) else { return .nothing }
        // Apps may bring slightly different versions of these, but a click lands in about the same place.
        let near = known.filter { hypot($0.hotSpot.x - cursor.hotSpot.x, $0.hotSpot.y - cursor.hotSpot.y) < 3 }
        let unlike = near.map { shape in zip(shape.mask, mask).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) } }
        if let least = unlike.min(), least < mask.count * 14, let i = unlike.firstIndex(of: least), let look = near[i].look { return look }
        if size.width <= 26, size.height >= 16, abs(cursor.hotSpot.x - size.width / 2) < 3, Self.isNarrow(mask) { return .beam }
        var rect = CGRect(origin: .zero, size: size)
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        guard size.width < 256, let own = image.cgImage(forProposedRect: &rect, context: nil, hints: [.ctm: AffineTransform(scale: scale * self.size)]) else { return .arrow }
        let columns = (0..<Self.side).filter { x in (0..<Self.side).contains { mask[$0 * Self.side + x] > 90 } }.map { CGFloat($0) / CGFloat(Self.side) * size.width }
        let width = max((columns.last ?? 0) + size.width / CGFloat(Self.side) - cursor.hotSpot.x, cursor.hotSpot.x - (columns.first ?? 0))
        return .picture(Picture(image: Laser.tinted(own, colors.ink, colors.rim) ?? own, size: size, hotSpot: cursor.hotSpot, width: min(width, 24)))
    }

    private static let side = 24

    /// The transparency of a picture, scaled to a small square, for comparing shapes.
    private static func outline(of image: NSImage) -> [UInt8]? {
        var rect = CGRect(origin: .zero, size: image.size), pixels = [UInt8](repeating: 0, count: side * side)
        guard let picture = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        let ok = pixels.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            c.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return ok ? pixels : nil
    }

    /// True for shapes that are a thin vertical line in the middle, like an I-beam.
    private static func isNarrow(_ mask: [UInt8]) -> Bool {
        let middle = (side / 3..<side * 2 / 3).map { y in (0..<side).filter { mask[y * side + $0] > 90 } }
        return middle.allSatisfy { !$0.isEmpty && $0.count <= side / 3 && $0.allSatisfy { abs($0 - side / 2) <= side / 5 } }
    }
}
