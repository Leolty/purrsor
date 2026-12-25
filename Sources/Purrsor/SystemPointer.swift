import AppKit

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

    private static func find<T>(_ name: String, as type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }  // -2 is RTLD_DEFAULT
    }

    private let visible = find("CGCursorIsVisible", as: Visible.self)
    private let seed = find("CGSCurrentCursorSeed", as: Seed.self)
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
        if let connection = Self.find("CGSMainConnectionID", as: Connection.self), let set = Self.find("CGSSetConnectionProperty", as: SetProperty.self) {
            _ = set(connection(), connection(), "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        }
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

    // MARK: What the pointer would look like

    /// A pointer that says more than "here", such as an I-beam or a resize arrow. The app shows these next to the cat.
    struct Glyph { let image: CGImage, size: CGSize, hotSpot: CGPoint, isText: Bool }

    private var lastSeed: Int32 = -1, lastLook: CFTimeInterval = 0
    private(set) var glyph: Glyph?
    private lazy var plain: [[UInt8]] = [NSCursor.arrow, .pointingHand].compactMap { Self.outline(of: $0.image) }

    /// Looks at the system's current pointer if it has changed. Returns true when `glyph` is new.
    func updateGlyph(now: CFTimeInterval) -> Bool {
        guard let seed, now - lastLook > 0.03 else { return false }
        let s = seed()
        guard s != lastSeed else { return false }
        lastSeed = s
        lastLook = now
        let before = glyph?.image
        glyph = NSCursor.currentSystem.flatMap(describe)
        return before !== glyph?.image
    }

    #if DEBUG
    func rehearse(_ cursor: NSCursor?) { glyph = cursor.flatMap(describe) }
    #endif

    private func describe(_ cursor: NSCursor) -> Glyph? {
        let image = cursor.image, size = image.size
        guard size.width > 1, size.height > 1, size.width < 256, let mask = Self.outline(of: image), mask.contains(where: { $0 > 40 }) else { return nil }
        // An ordinary arrow or hand, in any color: the cat takes its place.
        for p in plain where zip(p, mask).reduce(0, { $0 + abs(Int($1.0) - Int($1.1)) }) < p.count * 14 { return nil }
        var rect = CGRect(origin: .zero, size: size)
        let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        guard let picture = image.cgImage(forProposedRect: &rect, context: nil, hints: [.ctm: AffineTransform(scale: scale)]) else { return nil }
        let isText = size.width <= 26 && size.height >= 16 && abs(cursor.hotSpot.x - size.width / 2) < 3 && Self.isNarrow(mask)
        return Glyph(image: picture, size: size, hotSpot: cursor.hotSpot, isText: isText)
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
