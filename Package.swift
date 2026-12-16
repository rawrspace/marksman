// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SafariLinkwardenSync",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "SafariLinkwardenSync", targets: ["SyncApp"])],
    targets: [
        .target(name: "SyncCore"),
        .executableTarget(name: "SyncApp", dependencies: ["SyncCore"]),
        .executableTarget(name: "SyncCoreChecks", dependencies: ["SyncCore"], path: "Tests/SyncCoreChecks"),
    ]
)
