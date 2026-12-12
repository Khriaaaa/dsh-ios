// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DshMobile",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "DshKit", targets: ["DshKit"]),
        .library(name: "DshUI", targets: ["DshUI"]),
    ],
    targets: [
        .target(name: "DshKit", path: "Sources/DshKit"),
        .target(name: "DshUI", dependencies: ["DshKit"], path: "Sources/DshUI"),
        .testTarget(name: "DshKitTests", dependencies: ["DshKit"], path: "Tests/DshKitTests"),
    ]
)
