// swift-tools-version: 5.10
import PackageDescription

/// Kartos eigener Lernkern. Das Framework kommt aus dem Repo KartoCore, siehe scripts/kartocore.sh.
let package = Package(
    name: "KartoCore",
    platforms: [.macOS("15.0"), .iOS("18.0")],
    products: [.library(name: "KartoCore", targets: ["KartoCore"])],
    targets: [
        .binaryTarget(name: "KartoCoreFFI", path: "Frameworks/KartoCoreFFI.xcframework"),
        .target(name: "KartoCore", dependencies: ["KartoCoreFFI"]),
    ]
)
