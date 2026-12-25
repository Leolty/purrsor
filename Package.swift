// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "CatCatCursor",
    platforms: [.macOS(.v14)],
    products: [.library(name: "CatKit", targets: ["CatKit"])],
    targets: [
        // The cat: rig, animation, behavior, sound and Metal renderer. No windows, no app state.
        .target(name: "CatKit"),
        // The menu bar app.
        .executableTarget(name: "CatCatCursor", dependencies: ["CatKit"]),
        // Developer tool: renders stills, contact sheets and the README animations offline.
        .executableTarget(name: "catshot", dependencies: ["CatKit"]),
        .testTarget(name: "CatKitTests", dependencies: ["CatKit"]),
    ]
)
