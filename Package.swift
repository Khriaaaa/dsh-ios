// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DshMobile",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "DshKit", targets: ["DshKit"]),
        .library(name: "DshUI", targets: ["DshUI"]),
        // xtool picks this up as the app to package into an .ipa.
        .executable(name: "DshIos", targets: ["DshIos"]),
    ],
    targets: [
        .target(name: "DshKit", path: "Sources/DshKit"),
        .target(name: "DshUI", dependencies: ["DshKit"], path: "Sources/DshUI"),
        .executableTarget(
            name: "DshIos",
            dependencies: ["DshKit", "DshUI"],
            path: "Sources/DshApp"
        ),
        .testTarget(name: "DshKitTests", dependencies: ["DshKit"], path: "Tests/DshKitTests"),
    ]
)
