// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MandoTests",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(name: "Mando", path: ".."),
        .package(url: "https://gitlab.com/droppyformac1/droppykit.git", from: "1.35.0")
    ],
    targets: [
        .testTarget(name: "MandoTests", dependencies: [
            .product(name: "Mando", package: "Mando"),
            .product(name: "DroppyKitHarness", package: "droppykit")
        ], path: "MandoTests")
    ]
)
