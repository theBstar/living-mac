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
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "6.29.0")
    ],
    targets: [
        .target(
            name: "LivingMacCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift")
            ],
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
