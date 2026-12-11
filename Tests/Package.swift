// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GossipTests",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(name: "Gossip", path: ".."),
        .package(url: "https://gitlab.com/droppyformac1/droppykit.git", from: "1.35.0")
    ],
    targets: [
        .testTarget(name: "GossipTests", dependencies: [
            .product(name: "Gossip", package: "Gossip"),
            .product(name: "DroppyKitHarness", package: "droppykit")
        ], path: "GossipTests")
    ]
)
