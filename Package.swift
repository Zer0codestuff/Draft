// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Draft",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Draft", targets: ["Draft"])],
    targets: [
        .target(name: "DraftCore"),
        .executableTarget(name: "Draft", dependencies: ["DraftCore"]),
        .testTarget(name: "DraftCoreTests", dependencies: ["DraftCore"]),
        .testTarget(name: "DraftIntegrationTests", dependencies: ["Draft", "DraftCore"])
    ]
)
