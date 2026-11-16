// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BackerCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BackerCore", targets: ["BackerCore"])
    ],
    targets: [
        .target(name: "BackerCore"),
        .testTarget(name: "BackerCoreTests", dependencies: ["BackerCore"])
    ]
)
