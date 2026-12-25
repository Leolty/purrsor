@testable import CatKit

extension Pet {
    /// Somebody who is not a cat, to make sure that nothing depends on being one. It is also the example in docs/characters.md. The app does not have it.
    static let fox: Pet = {
        let white = Vec3(0.97, 0.95, 0.92), dark = Vec3(0.23, 0.15, 0.13), eye = Vec3(0.16, 0.09, 0.07)
        var look = Look(fur: Vec3(0.88, 0.41, 0.16), folds: Vec3(0.66, 0.28, 0.10), eyes: .init(ring: eye, inside: eye, lines: eye, radius: 0.082, at: Vec2(0.205, 0.03)), mouth: 0.16)
        look.patches = [
            .init(.head, at: Vec3(0.30, 0.26, -0.22), size: Vec3(0.34, 0.26, 0.22), color: white),  // cheeks
            .init(.head, at: Vec3(0.44, 0, -0.10), size: Vec3(0.10, 0.055, 0.042), color: dark),  // nose
            .init(.head, at: Vec3(-0.05, 0.37, 0.80), size: Vec3(0.30, 0.20, 0.20), color: dark),  // tips of the ears
            .init(.body, at: Vec3(0.60, 0, -0.16), size: Vec3(0.30, 0.24, 0.34), color: white),  // chest
            .init(.legs, from: 0.55, color: dark),
            .init(.tail, from: 0.68, color: white),
        ]
        var build = Proportions()
        build.skull = Vec3(0.46, 0.54, 0.41)
        build.jaw = Vec3(0.36, 0.30, 0.25)
        build.jawAt = Vec3(0.19, 0, -0.12)
        build.earTip = Vec3(-0.05, 0.40, 0.90)
        build.earShape = Vec4(0.24, 0.03, 1.5, 1.4)
        build.tail = Vec4(0.08, 0.05, 1, 0.12)
        return Pet(id: "fox", name: "Fox", look: look, build: build, word: "YIP!")
    }()
}
