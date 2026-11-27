// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GroundTruth",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "GroundTruth", targets: ["GroundTruth"])
    ],
    targets: [
        .target(name: "GroundTruth"),
        .testTarget(name: "GroundTruthTests", dependencies: ["GroundTruth"])
    ]
)
