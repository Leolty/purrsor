/// Turns what macOS says about the mouse buttons, once per frame, into presses and releases.
public struct Buttons {
    /// How often each button has gone down since the Mac started.
    public struct Presses: Equatable, Sendable {
        public var left: UInt32, right: UInt32, other: UInt32
        public init(left: UInt32 = 0, right: UInt32 = 0, other: UInt32 = 0) { self.left = left; self.right = right; self.other = other }
    }

    private var presses: Presses
    private var isDown = false

    public init(_ presses: Presses) { self.presses = presses }

    /// What happened since the last call. `isAnyDown` is whether any button is down right now.
    ///
    /// A quick click can begin and end between two calls. It is released as well, or the cat would hold on to the pointer as if it were dragging.
    public mutating func update(_ now: Presses, isAnyDown: Bool) -> [Cat.Event] {
        var events: [Cat.Event] = []
        if now.left != presses.left { events.append(.press(.left)) }
        if now.right != presses.right { events.append(.press(.right)) }
        if now.other != presses.other { events.append(.press(.both)) }
        if !isAnyDown, isDown || !events.isEmpty { events.append(.release) }
        presses = now
        isDown = isAnyDown
        return events
    }
}
