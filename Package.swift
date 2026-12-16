// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Marksman",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "Marksman", targets: ["SyncApp"])],
    targets: [
        .target(name: "SyncCore"),
        .executableTarget(name: "SyncApp", dependencies: ["SyncCore"]),
        .executableTarget(name: "SyncCoreChecks", dependencies: ["SyncCore"], path: "Tests/SyncCoreChecks"),
    ]
)
