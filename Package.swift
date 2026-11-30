// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ATHWorkspaceCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "ATHWorkspaceCore", targets: ["ATHWorkspaceCore"])],
    targets: [
        .target(name: "ATHWorkspaceCore", path: "ATHWorkspaceCore"),
        .testTarget(name: "ATHWorkspaceCoreTests", dependencies: ["ATHWorkspaceCore"])
    ]
)
