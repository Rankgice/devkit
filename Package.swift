// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "ECSDevKit",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ECSDevKit",
            path: "Sources/ECSDevKit"
        ),
    ]
)
