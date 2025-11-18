// swift-tools-version: 5.9
import PackageDescription

// Portable Resonance domain modules. The iOS application target consumes these
// through a local Swift package reference; the same modules build and test on
// Linux, so the measurement, parsing, export and persistence contracts are
// verified without Xcode.
let package = Package(
    name: "ResonanceKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v13),
    ],
    products: [
        .library(name: "ResonanceCore", targets: ["ResonanceCore"]),
        .library(name: "ResonanceData", targets: ["ResonanceData"]),
        .library(name: "ResonanceTheme", targets: ["ResonanceTheme"]),
    ],
    targets: [
        .target(
            name: "ResonanceCore",
            path: "Sources/ResonanceCore"
        ),
        .target(
            name: "ResonanceData",
            dependencies: ["ResonanceCore"],
            path: "Sources/ResonanceData"
        ),
        .target(
            name: "ResonanceTheme",
            path: "Sources/ResonanceTheme"
        ),
        .testTarget(
            name: "ResonanceCoreTests",
            dependencies: ["ResonanceCore"],
            path: "Tests/ResonanceCoreTests"
        ),
        .testTarget(
            name: "ResonanceDataTests",
            dependencies: ["ResonanceCore", "ResonanceData"],
            path: "Tests/ResonanceDataTests"
        ),
    ]
)
