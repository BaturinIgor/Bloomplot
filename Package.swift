// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BloomCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "BloomCore", targets: ["BloomCore"]),
        .executable(name: "bloomgen", targets: ["bloomgen"]),
    ],
    targets: [
        .target(name: "BloomCore"),
        .executableTarget(name: "bloomgen", dependencies: ["BloomCore"]),
        .testTarget(name: "BloomCoreTests", dependencies: ["BloomCore"]),
    ]
)
