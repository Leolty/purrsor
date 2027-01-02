import CoreGraphics

/// The windows that lie over the cat, such as the one in which macOS asks for a password.
///
/// macOS keeps those in a space of their own, above everything an app can show, whatever level its windows have. That protects them, so the cat does not try to get on top.
/// Over such a window the Mac's own pointer, which is above them all, has to take its place again.
public struct Covers: Sendable {
    public struct Window: Sendable {
        let layer: Int, alpha: Double, frame: CGRect, isOurs: Bool
        public init(layer: Int, alpha: Double, frame: CGRect, isOurs: Bool) { self.layer = layer; self.alpha = alpha; self.frame = frame; self.isOurs = isOurs }
    }

    private var frames: [CGRect] = []
    private var lastLook = -Double.infinity, isLooking = false, hasMoved = true

    public init() {}

    public var isEmpty: Bool { frames.isEmpty }

    /// Whether something lies over the cat at this point.
    public func contain(_ p: CGPoint) -> Bool { frames.contains { $0.contains(p) } }

    public mutating func moved() { hasMoved = true }

    /// Whether it is time to look again. Asking costs a little, so it is done less often while the mouse lies still and there is nothing to get out of the way for.
    public mutating func shouldLook(at now: Double) -> Bool {
        guard !isLooking, now - lastLook > (hasMoved || !isEmpty ? 0.25 : 1) else { return false }
        lastLook = now
        isLooking = true
        hasMoved = false
        return true
    }

    /// - Parameters:
    ///   - windows: everything above the cat's own window.
    ///   - displays: a window that fills one of them is left out. It is see-through, or an app on its way to full screen.
    ///   - pointerLayer: where macOS keeps the pointer itself, and the dots that tell about the camera and the microphone.
    public mutating func found(_ windows: [Window], displays: [CGRect], pointerLayer: Int) {
        isLooking = false
        frames = windows.filter { w in
            !w.isOurs && w.layer != pointerLayer && w.alpha > 0.1 && !displays.contains { w.frame.insetBy(dx: -1, dy: -1).contains($0) }
        }.map(\.frame)
    }

    /// Nothing is known anymore, for example after a pause.
    public mutating func forget() { frames = []; hasMoved = true }
}
