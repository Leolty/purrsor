import simd

/// Someone who can be after the pointer: what they are called, how they are painted and built, how they move and what they sound like.
///
/// To add a character, describe it at the end of this file and put it into `all`. The menu, the home window, the settings and the tests take it from there. The guide is in docs/characters.md.
public struct Pet: Identifiable, Hashable, Sendable {
    /// Kept in people's settings, so it must stay the same once it has been released.
    public let id: String
    /// As it appears in the menu.
    public let name: String
    public var look: Look
    /// The sizes of its parts.
    public var build: Proportions
    /// Turns an animation and a moment in it, from 0 to 1, into a pose. Everyone who walks on four legs can share the cat's.
    public var poses: @Sendable (Clip, Float) -> Pose
    /// What it says when the volume changes, in capital letters.
    public var word: String
    /// How that sounds, as samples. Another seed gives a slightly different sound. Without this it meows, in the voice that was chosen in the settings.
    public var call: (@Sendable (_ seed: UInt64) -> [Float])?
    /// How it sounds when it is stroked. Without this it purrs the way that was chosen in the settings.
    public var purr: (@Sendable (_ seed: UInt64) -> [Float])?

    public init(id: String, name: String, look: Look, build: Proportions = .standard, word: String = "MEOW!",
                poses: @escaping @Sendable (Clip, Float) -> Pose = { $0.pose(at: $1) },
                call: (@Sendable (UInt64) -> [Float])? = nil, purr: (@Sendable (UInt64) -> [Float])? = nil) {
        self.id = id; self.name = name; self.look = look; self.build = build; self.word = word
        self.poses = poses; self.call = call; self.purr = purr
    }

    public static func == (a: Pet, b: Pet) -> Bool { a.shape == b.shape && a.look == b.look }
    public func hash(into h: inout Hasher) { h.combine(shape); h.combine(look) }

    /// Everything that decides how much room someone takes up.
    public struct Shape: Hashable, Sendable { let id: String, build: Proportions, outline: Float }
    public var shape: Shape { Shape(id: id, build: build, outline: look.outline) }
}

/// How a character is painted. Colors are red, green and blue from 0 to 1, as they appear on the screen.
public struct Look: Hashable, Sendable {
    /// `socks` stands for paws, chest and tip of the tail in another color.
    public enum Pattern: String, Codable, CaseIterable, Sendable { case plain, tabby, socks }

    public struct Eyes: Hashable, Sendable {
        /// The line around an open eye, and what is inside it. Without the latter the fur shows.
        public var ring: Vec3, inside: Vec3?
        /// The lines that closed, smiling and dizzy eyes are made of.
        public var lines: Vec3
        public var radius: Float
        /// Seen from the middle of the face: how far to the side they are, and how far up.
        public var at: Vec2

        public init(ring: Vec3, inside: Vec3? = nil, lines: Vec3, radius: Float, at: Vec2 = Vec2(0.215, 0.045)) {
            self.ring = ring; self.inside = inside; self.lines = lines; self.radius = radius; self.at = at
        }
    }

    /// An area in another color, such as a white belly, a black nose or the tip of a tail.
    public struct Patch: Hashable, Sendable {
        public enum Part: Float, Sendable { case head, body, legs, tail }
        public var part: Part
        /// On the head and the body, an egg by its middle and its radii: forward, left, up. What is on the left is on the right as well.
        /// On the legs and the tail, only the first number of `at` counts: how far along the color begins, from 0 to 1. It goes on to the end.
        public var at: Vec3, size: Vec3
        public var color: Vec3

        public init(_ part: Part, at: Vec3, size: Vec3, color: Vec3) { self.part = part; self.at = at; self.size = size; self.color = color }
        public init(_ part: Part, from start: Float, color: Vec3) { self.init(part, at: Vec3(start, 0, 0), size: .one, color: color) }
    }
    /// How many patches the shader has room for. White socks and a bib take four of them.
    public static let mostPatches = 12

    public var fur: Vec3
    /// The second color is for the marks of the pattern, if it has any.
    public var pattern: Pattern, marks: Vec3
    /// Later ones cover earlier ones.
    public var patches: [Patch]
    /// Thin lines where one part passes in front of another. They should stand out from the fur, but not by much.
    public var folds: Vec3
    /// The outline that sets the character off from whatever is behind it, and how wide it is in cat units.
    public var border: Vec3, outline: Float
    public var eyes: Eyes
    /// How far the mouth is below the middle of the face.
    public var mouth: Float

    public init(fur: Vec3, pattern: Pattern = .plain, marks: Vec3 = .zero, patches: [Patch] = [], folds: Vec3, border: Vec3 = Vec3(0.957, 0.957, 0.949), outline: Float = 0.075, eyes: Eyes, mouth: Float = 0.135) {
        self.fur = fur; self.pattern = pattern; self.marks = marks; self.patches = patches
        self.folds = folds; self.border = border; self.outline = outline; self.eyes = eyes; self.mouth = mouth
    }
}

// MARK: - The characters

extension Pet {
    /// Everyone there is, in the order of the menu.
    public static let all: [Pet] = [black, orange]

    /// The one with this id, or the first one.
    public static func named(_ id: String?) -> Pet { all.first { $0.id == id } ?? all[0] }

    public static let black: Pet = {
        let amber = Vec3(0.885, 0.710, 0.275)
        return Pet(id: "black", name: "Black cat", look: Look(fur: Vec3(repeating: 0.012), folds: Vec3(repeating: 0.255), eyes: .init(ring: amber, lines: amber, radius: 0.1155)))
    }()

    public static let orange = Pet(id: "orange", name: "Orange cat", look: Look(
        fur: Vec3(0.922, 0.549, 0.200), pattern: .tabby, marks: Vec3(0.765, 0.380, 0.067), folds: Vec3(0.70, 0.33, 0.07),
        eyes: .init(ring: Vec3(0.98, 0.95, 0.84), inside: Vec3(repeating: 0.03), lines: Vec3(0.10, 0.045, 0.02), radius: 0.118)))
}

// MARK: - Reaching for the pointer

extension Pet {
    /// Where a paw is when it hits the pointer, in the character's own frame: on the ground in front of it, and with the arm stretched up beside the head.
    func reach(_ swat: Clip) -> (low: Vec3, high: Vec3) {
        func paw(_ p: Pose) -> Vec3 {
            func at(_ c: Channel) -> Vec3 { Vec3(p.values[c.rawValue], p.values[c.rawValue + 1], p.values[c.rawValue + 2] + build.leg.z) }
            return swat == .left ? at(.frontLeftF) : swat == .right ? at(.frontRightF) : (at(.frontLeftF) + at(.frontRightF)) / 2
        }
        return (paw(poses(swat, 0.5)), paw(raised(swat)))
    }

    /// As when it lifts a paw to strike, but with the arm stretched up as far as it goes.
    private func raised(_ swat: Clip) -> Pose {
        var p = poses(swat, 0.27)
        let up = p[.chestU] + 0.92
        if swat != .right { p[.frontLeftF] = 0.5; p[.frontLeftL] = 0.70; p[.frontLeftU] = up }
        if swat != .left { p[.frontRightF] = 0.5; p[.frontRightL] = -0.70; p[.frontRightU] = up }
        p[.headPitch] += 8
        return p
    }

    /// How far a half raised arm goes around the head instead of past its cheek, in the character's own frame. `up` is 0 for the ground and 1 for as high as it goes.
    func detour(_ up: Float) -> Vec3 { Vec3(0.55, 0, 0.15) * (4 * up * (1 - up)) }

    /// A swat at something that is `up` above the ground.
    func swat(_ swat: Clip, at u: Float, up: Float) -> Pose {
        guard up > 0 else { return poses(swat, u) }
        var p = Pose.mix(poses(swat, u), tap(swat, at: u), up)
        let more = detour(up) * ramp(0.2, 0.4, u) * (1 - ramp(0.62, 0.9, u))
        for (paw, other) in [(Channel.frontLeftF, Clip.right), (.frontRightF, .left)] where swat != other {
            p.values[paw.rawValue] += more.x
            p.values[paw.rawValue + 2] += more.z
        }
        return p
    }

    /// The same moments as in the swat itself: the paw goes up, comes down on the pointer, stays there for a blink, and the cat stands again.
    func tap(_ swat: Clip, at u: Float) -> Pose {
        let up = raised(swat)
        var over = up
        for c in [Channel.frontLeftU, .frontRightU] where up[c] > 0.6 { over[c] += 0.28 }
        if u < 0.3 { return .mix(poses(swat, u), over, ramp(0, 0.2, u)) }
        if u < 0.62 { return .mix(over, up, ramp(0.30, 0.42, u)) }
        return .mix(up, poses(swat, 1), ramp(0.62, 1, u))
    }
}
