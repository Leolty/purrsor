import simd

/// What someone has changed about a character: colors, and the size of some parts. Whatever is nil stays the way the character was drawn.
///
/// It is kept apart from the character, so that it can be saved, undone, and used with every character there will ever be.
public struct Taste: Codable, Hashable, Sendable {
    public var fur: Vec3?, eyes: Vec3?, border: Vec3?
    /// The pattern of the fur, and the color of its marks.
    public var pattern: Look.Pattern?, marks: Vec3?
    /// How large these parts are, compared with how they were drawn.
    public var eyeSize: Float?, ears: Float?, tail: Float?, body: Float?, outline: Float?

    public init() {}

    /// How far each size can be moved.
    public enum Size: CaseIterable, Sendable {
        case eyes, ears, tail, body, outline
        public var range: ClosedRange<Float> {
            switch self {
            case .eyes: 0.6...1.5
            case .ears: 0.4...1.5
            case .tail: 0.4...1.4
            case .body: 0.8...1.3
            case .outline: 0...2
            }
        }
    }

    public subscript(_ size: Size) -> Float {
        get {
            switch size {
            case .eyes: eyeSize ?? 1
            case .ears: ears ?? 1
            case .tail: tail ?? 1
            case .body: body ?? 1
            case .outline: outline ?? 1
            }
        }
        set {
            // Close to the middle it snaps to how the character was drawn. Steps too small to see are not worth measuring the character anew.
            let v = clamp((newValue * 50).rounded() / 50, size.range.lowerBound, size.range.upperBound), value: Float? = abs(v - 1) < 0.03 ? nil : v
            switch size {
            case .eyes: eyeSize = value
            case .ears: ears = value
            case .tail: tail = value
            case .body: body = value
            case .outline: outline = value
            }
        }
    }
}

extension Pet {
    /// The character with someone's changes. Colors that were not chosen follow the ones that were, so that eyes and creases never disappear in the fur.
    public func with(_ taste: Taste) -> Pet {
        var pet = self
        if let pattern = taste.pattern { pet.look.pattern = pattern }
        if let fur = taste.fur {
            pet.look.fur = fur
            pet.look.folds = Look.shade(of: fur, strength: 0.25)
            pet.look.eyes.inside = Look.isDark(fur) ? nil : Vec3(repeating: 0.03)
        }
        if let marks = taste.marks {
            pet.look.marks = marks
        } else if taste.fur != nil || taste.pattern != nil && taste.pattern != look.pattern {
            pet.look.marks = Look.marks(of: pet.look.pattern, on: pet.look.fur)
        }
        if let eyes = taste.eyes { pet.look.eyes.ring = eyes }
        if taste.eyes != nil || taste.fur != nil {
            // Closed and smiling eyes are drawn on the fur itself.
            let ring = pet.look.eyes.ring, fur = pet.look.fur
            pet.look.eyes.lines = abs(Look.brightness(ring) - Look.brightness(fur)) > 0.3 ? ring : Look.isDark(fur) ? Vec3(0.95, 0.92, 0.85) : Vec3(0.10, 0.06, 0.04)
        }
        if let border = taste.border { pet.look.border = border }
        pet.look.outline *= taste[.outline]
        pet.look.eyes.radius *= taste[.eyes]
        pet.build.earTip = build.earRoot + (build.earTip - build.earRoot) * taste[.ears]
        pet.build.earShape.x *= 1 + (taste[.ears] - 1) * 0.3
        pet.build.tailLength *= taste[.tail]
        pet.build.girth *= taste[.body]
        return pet
    }
}

extension Look {
    static func brightness(_ c: Vec3) -> Float { simd_dot(c, Vec3(0.2126, 0.7152, 0.0722)) }
    static func isDark(_ c: Vec3) -> Bool { brightness(c) < 0.22 }

    /// A color that stands out a little: darker on light fur, lighter on dark fur.
    static func shade(of c: Vec3, strength: Float) -> Vec3 { isDark(c) ? c + (1 - c) * strength : c * (1 - 1.4 * strength) }

    /// Marks that go with a fur nobody has chosen marks for.
    static func marks(of pattern: Pattern, on fur: Vec3) -> Vec3 {
        switch pattern {
        case .plain, .tabby: shade(of: fur, strength: 0.18)
        case .socks: brightness(fur) > 0.8 ? Vec3(0.30, 0.24, 0.21) : Vec3(0.965, 0.955, 0.93)
        }
    }

    /// White paws, a white bib and a white tip of the tail, or whatever color the marks have. A cat with dark paws has no dark bib.
    var allPatches: [Patch] {
        guard pattern == .socks else { return patches }
        let paws = [Patch(.legs, from: 0.42, color: marks), Patch(.tail, from: 0.84, color: marks)]
        guard Look.brightness(marks) > Look.brightness(fur) else { return paws + patches }
        let whenStanding = Patch(.body, at: Vec3(0.60, 0, -0.16), size: Vec3(0.30, 0.25, 0.34), color: marks), whenSitting = Patch(.body, at: Vec3(0.36, 0, -0.34), size: Vec3(0.46, 0.25, 0.34), color: marks)
        return paws + [whenStanding, whenSitting] + patches
    }
}
