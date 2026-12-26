// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RoundRobinCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "RoundRobinCore", targets: ["RoundRobinCore"]),
    ],
    targets: [
        .target(
            name: "RoundRobinCore",
            path: "Sources/RoundRobinCore"
        ),
        .testTarget(
            name: "RoundRobinCoreTests",
            dependencies: ["RoundRobinCore"],
            path: "Tests/RoundRobinCoreTests"
        ),
    ]
)
