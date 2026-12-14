// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LyricBar",
    platforms: [
        .macOS("15.0")
    ],
    targets: [
        .target(
            name: "LyricBarKit",
            path: "Sources/LyricBarKit"
        ),
        .executableTarget(
            name: "LyricBar",
            dependencies: ["LyricBarKit"],
            path: "Sources/LyricBar"
        ),
        .testTarget(
            name: "LyricBarTests",
            dependencies: ["LyricBar"],
            path: "Tests/LyricBarTests"
        )
    ]
)
