/// Decides how the cat keeps out of screenshots, as a Mac's own pointer does.
///
/// Every shortcut for one starts with Command and Shift. ⇧⌘3 takes the picture at once, so as soon as both keys are down, the cat can't be photographed any more, although it stays on the screen.
/// The other shortcuts let people choose a region or a window first. Meanwhile the cat is gone. Otherwise it would be taken for the window they want.
public struct Shyness {
    /// Seconds after the keys during which a picture may be taken, or the tool may open.
    public static let reflex: Double = 1.6
    /// Seconds without the tool until the cat comes back. The picture is taken a moment after the tool has closed.
    public static let calm: Double = 0.6

    private var keys = -Double.infinity, tool = -Double.infinity

    public init() {}

    /// Pictures of the screen don't show the cat.
    public func isUnseen(at time: Double) -> Bool { time - keys < Shyness.reflex }
    /// The cat isn't there at all.
    public func isGone(at time: Double) -> Bool { time - tool < Shyness.calm }

    /// Call once per frame.
    /// - Parameters:
    ///   - keys: Command and Shift are held.
    ///   - tool: Somebody is choosing what to photograph.
    public mutating func notice(keys: Bool, tool: Bool, at time: Double) {
        if keys { self.keys = time }
        if tool { self.tool = time }
    }
}
