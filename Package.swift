// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClearDesk",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ClearDeskCore", targets: ["ClearDeskCore"]),
        .executable(name: "ClearDesk", targets: ["ClearDesk"]),
    ],
    targets: [
        .target(name: "ClearDeskCore"),
        .executableTarget(name: "ClearDesk", dependencies: ["ClearDeskCore"]),
        .testTarget(name: "ClearDeskCoreTests", dependencies: ["ClearDeskCore"]),
    ]
)
