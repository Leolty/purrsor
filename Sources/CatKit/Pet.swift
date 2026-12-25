import simd

/// Someone who can be after the pointer: what they are called, how they are painted and built, how they move and what they sound like.
///
/// To add a character, describe it at the end of this file and put it into `all`. The menu, the home window, the settings and the tests take it from there. The guide is in docs/characters.md.
public struct Pet: Identifiable, Equatable, Sendable {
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
    /// How that sounds, and how it sounds when it is stroked, as samples. Another seed gives a slightly different sound.
    public var call: @Sendable (_ seed: UInt64) -> [Float], purr: @Sendable (_ seed: UInt64) -> [Float]

    public init(id: String, name: String, look: Look, build: Proportions = .standard, word: String = "MEOW!",
                poses: @escaping @Sendable (Clip, Float) -> Pose = { $0.pose(at: $1) },
                call: @escaping @Sendable (UInt64) -> [Float] = { Voice.meow(seed: $0) }, purr: @escaping @Sendable (UInt64) -> [Float] = { Voice.purr(seed: $0) }) {
        self.id = id; self.name = name; self.look = look; self.build = build; self.word = word
        self.poses = poses; self.call = call; self.purr = purr
    }

    public static func == (a: Pet, b: Pet) -> Bool { a.id == b.id }
}

/// How a character is painted. Colors are red, green and blue from 0 to 1, as they appear on the screen.
public struct Look: Sendable {
    public enum Pattern: Float, Sendable { case plain, tabby }

    public struct Eyes: Sendable {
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
    public struct Patch: Sendable {
        public enum Part: Float, Sendable { case head, body, legs, tail }
        public var part: Part
        /// On the head and the body, an egg by its middle and its radii: forward, left, up. What is on the left is on the right as well.
        /// On the legs and the tail, only the first number of `at` counts: how far along the color begins, from 0 to 1. It goes on to the end.
        public var at: Vec3, size: Vec3
        public var color: Vec3

        public init(_ part: Part, at: Vec3, size: Vec3, color: Vec3) { self.part = part; self.at = at; self.size = size; self.color = color }
        public init(_ part: Part, from start: Float, color: Vec3) { self.init(part, at: Vec3(start, 0, 0), size: .one, color: color) }
    }
    /// How many patches the shader has room for.
    public static let mostPatches = 8

    public var fur: Vec3
    /// The second color is for the marks of the pattern, if it has any.
    public var pattern: Pattern, marks: Vec3
    /// Later ones cover earlier ones.
    public var patches: [Patch]
    /// Thin lines where one part passes in front of another. They should stand out from the fur, but not by much.
    public var folds: Vec3
    /// The outline that sets the character off from whatever is behind it.
    public var border: Vec3
    public var eyes: Eyes
    /// How far the mouth is below the middle of the face.
    public var mouth: Float

    public init(fur: Vec3, pattern: Pattern = .plain, marks: Vec3 = .zero, patches: [Patch] = [], folds: Vec3, border: Vec3 = Vec3(0.957, 0.957, 0.949), eyes: Eyes, mouth: Float = 0.135) {
        self.fur = fur; self.pattern = pattern; self.marks = marks; self.patches = patches
        self.folds = folds; self.border = border; self.eyes = eyes; self.mouth = mouth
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
