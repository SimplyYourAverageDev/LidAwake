// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LidAwake",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "LidAwake", path: "Sources/LidAwake")
    ]
)
