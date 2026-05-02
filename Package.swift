// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LivingMac",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "LivingMac", targets: ["LivingMacApp"]),
        .library(name: "LivingMacCore", targets: ["LivingMacCore"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "LivingMacCore",
            path: "Sources/LivingMacCore"
        ),
        .executableTarget(
            name: "LivingMacApp",
            dependencies: ["LivingMacCore"],
            path: "Sources/LivingMacApp"
        ),
        .testTarget(
            name: "LivingMacTests",
            dependencies: ["LivingMacCore"],
            path: "Tests/LivingMacTests"
        )
    ]
)
