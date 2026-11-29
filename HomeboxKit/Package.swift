// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HomeboxKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "HomeboxKit", targets: ["HomeboxKit"]),
    ],
    targets: [
        .target(name: "HomeboxKit"),
        .testTarget(
            name: "HomeboxKitTests",
            dependencies: ["HomeboxKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
