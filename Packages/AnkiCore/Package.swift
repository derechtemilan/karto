// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AnkiCore",
    platforms: [.macOS("15.0"), .iOS("18.0")],
    products: [.library(name: "AnkiCore", targets: ["AnkiCore"])],
    dependencies: [
        .package(url: "https://github.com/apple/swift-protobuf.git", from: "1.28.0")
    ],
    targets: [
        .binaryTarget(name: "AnkiCoreFFI", path: "Frameworks/AnkiCoreFFI.xcframework"),
        .target(
            name: "AnkiCore",
            dependencies: ["AnkiCoreFFI", .product(name: "SwiftProtobuf", package: "swift-protobuf")],
            linkerSettings: [
                .linkedLibrary("c++"), .linkedLibrary("z"),
                .linkedFramework("Security"), .linkedFramework("SystemConfiguration"),
            ]
        ),
        .testTarget(name: "AnkiCoreTests", dependencies: ["AnkiCore"]),
    ]
)
