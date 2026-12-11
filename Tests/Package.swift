// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GossipTests",
    platforms: [.macOS(.v14)],
    dependencies: [.package(name: "Gossip", path: "..")],
    targets: [
        .testTarget(name: "GossipTests", dependencies: [.product(name: "Gossip", package: "Gossip")], path: "GossipTests")
    ]
)
