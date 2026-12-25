import simd

/// Decides when the pointer and the cat are out of sight: when a Mac would hide its own pointer, and at no other time.
///
/// There are three such moments. Someone types, and the pointer would be in the way of the words. A film fills the screen. Or the app in front has asked for no pointer at all.
public struct Presence {
    /// Two keys within this many seconds count as typing. One on its own may be a space bar that pauses a song.
    public static let rhythm: Double = 2
    /// The pointer comes back after moving this far, in points. A desk that shakes while someone types moves it less.
    public static let nudge: Float = 3
    /// A film may hide the pointer after this many seconds without the mouse.
    public static let patience: Double = 3

    /// Whether typing hides them.
    public var hidesWhileTyping = true
    /// The app in front shows an empty pointer.
    public var isBlank = false
    /// The app in front fills the screen and keeps it awake.
    public var isWatching = false

    private var isTyping = false
    private var lastKey = -Double.infinity
    private var lastUse = -Double.infinity
    private var at: Vec2

    public init(at p: Vec2, time: Double) { at = p; lastUse = time }

    public func isHidden(at time: Double) -> Bool { isBlank || (isTyping && hidesWhileTyping) || (isWatching && time - lastUse > Presence.patience) }

    /// Seconds since the mouse was last used.
    public func rest(at time: Double) -> Double { time - lastUse }

    /// - Parameter isShortcut: whether Command or Control was held. Copying something is not typing.
    public mutating func pressedKey(at time: Double, isShortcut: Bool) {
        guard !isShortcut else { return }
        if time - lastKey < Presence.rhythm { isTyping = true }
        lastKey = time
    }

    /// Call once per frame with the pointer's position.
    public mutating func moved(to p: Vec2, at time: Double) {
        if simd_distance(p, at) > Presence.nudge { usedMouse(at: time); at = p }
    }

    /// Clicking and scrolling bring them back, too. Everything else that happens has nothing to do with the mouse.
    public mutating func usedMouse(for event: Cat.Event, at time: Double) {
        switch event {
        case .press, .release, .scroll: usedMouse(at: time)
        default: break
        }
    }

    public mutating func usedMouse(at time: Double) {
        isTyping = false
        lastKey = -.infinity
        lastUse = time
    }
}
