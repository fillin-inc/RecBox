// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "recbox",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "recbox", path: "Sources/recbox"),
        .testTarget(name: "recboxTests", dependencies: ["recbox"], path: "Tests/recboxTests"),
    ]
)
