// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "photo-dedup",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "PhotoDedupCore",
            targets: ["PhotoDedupCore"]
        ),
        .executable(
            name: "photo-dedup",
            targets: ["photo-dedup"]
        ),
        .executable(
            name: "PhotoDedupApp",
            targets: ["PhotoDedupApp"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "6.24.0"),
    ],
    targets: [
        // Core library - shared duplicate detection logic
        .target(
            name: "PhotoDedupCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        // CLI executable
        .executableTarget(
            name: "photo-dedup",
            dependencies: [
                "PhotoDedupCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        // GUI app - placeholder, will be expanded later
        .executableTarget(
            name: "PhotoDedupApp",
            dependencies: [
                "PhotoDedupCore",
            ]
        ),
        // Unit tests for core library
        .testTarget(
            name: "PhotoDedupCoreTests",
            dependencies: ["PhotoDedupCore"]
        ),
        // Integration tests for the GUI app
        .testTarget(
            name: "PhotoDedupAppTests",
            dependencies: [
                "PhotoDedupApp",
                "PhotoDedupCore",
            ]
        ),
    ]
)
