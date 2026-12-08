// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Simple",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    products: [
        .library(name: "SimpleCore", targets: ["SimpleCore"]),
        .library(name: "ShiftEngine", targets: ["ShiftEngine"]),
        .library(name: "DropEngine", targets: ["DropEngine"]),
    ],
    targets: [
        .target(
            name: "SimpleCore",
            path: "Sources/SimpleCore"
        ),
        .target(
            name: "ShiftEngine",
            dependencies: ["SimpleCore"],
            path: "Sources/ShiftEngine"
        ),
        .target(
            name: "DropEngine",
            dependencies: ["SimpleCore"],
            path: "Sources/DropEngine"
        ),
        .testTarget(
            name: "SimpleCoreTests",
            dependencies: ["SimpleCore"],
            path: "Tests/SimpleCoreTests"
        ),
        .testTarget(
            name: "ShiftEngineTests",
            dependencies: ["ShiftEngine", "SimpleCore"],
            path: "Tests/ShiftEngineTests"
        ),
        .testTarget(
            name: "DropEngineTests",
            dependencies: ["DropEngine", "SimpleCore"],
            path: "Tests/DropEngineTests"
        ),
    ]
)
