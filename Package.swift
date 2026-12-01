// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "recframe",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "recframe", path: "Sources/recframe"),
        .testTarget(name: "recframeTests", dependencies: ["recframe"], path: "Tests/recframeTests"),
    ]
)
