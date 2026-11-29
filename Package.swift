// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Gossip",
    platforms: [.macOS(.v14)],
    products: [
        // A droplet is a loadable bundle, so its product is a dynamic library.
        // Do not make it static: the app already carries DroppyKit, and a
        // second copy inside the droplet gives the same type two metadata
        // records, which fails every cast between them.
        .library(name: "Gossip", type: .dynamic, targets: ["Gossip"])
    ],
    dependencies: [
        .package(url: "https://gitlab.com/droppyformac1/droppykit.git", from: "1.30.0")
    ],
    targets: [
        .target(
            name: "Gossip",
            dependencies: [.product(name: "DroppyKit", package: "droppykit")]
        ),
        .executableTarget(
            name: "GossipHarness",
            dependencies: [
                "Gossip",
                .product(name: "DroppyKitHarness", package: "droppykit")
            ]
        ),
        .testTarget(name: "GossipTests", dependencies: ["Gossip"])
    ]
)
