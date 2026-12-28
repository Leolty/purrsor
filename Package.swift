// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Purrsor",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [.library(name: "CatKit", targets: ["CatKit"])],
    targets: [
        // The cat: rig, animation, behavior, sound and Metal renderer. No windows, no app state.
        .target(name: "CatKit", resources: ["meow", "mrow", "mew", "purr-soft", "purr-kitten"].map { .embedInCode("Sounds/\($0).m4a") }),
        // The menu bar app.
        .executableTarget(name: "Purrsor", dependencies: ["CatKit"], resources: [.process("Resources")]),
        // Developer tool: renders stills, contact sheets and the README animations offline.
        .executableTarget(name: "catshot", dependencies: ["CatKit"]),
        .testTarget(name: "CatKitTests", dependencies: ["CatKit"]),
    ]
)
