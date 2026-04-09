// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CodexNotify",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "CodexNotifyKit",
            targets: ["CodexNotifyKit"]
        ),
        .executable(
            name: "CodexNotify",
            targets: ["CodexNotify"]
        ),
    ],
    targets: [
        .target(
            name: "CodexNotifyKit"
        ),
        .executableTarget(
            name: "CodexNotify",
            dependencies: ["CodexNotifyKit"],
            path: "Sources/CodexNotify"
        ),
        .testTarget(
            name: "CodexNotifyKitTests",
            dependencies: ["CodexNotifyKit"]
        ),
        .testTarget(
            name: "CodexNotifyTests",
            dependencies: ["CodexNotify"],
            path: "Tests/CodexNotifyTests"
        ),
    ]
)
