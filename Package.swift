// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Nab",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NabCore"),
        .executableTarget(name: "Nab", dependencies: ["NabCore"]),
        .testTarget(name: "NabCoreTests", dependencies: ["NabCore"]),
    ]
)
