// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AtelierCore",
    defaultLocalization: "fr",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "AtelierCore", targets: ["AtelierCore"])],
    targets: [
        .target(name: "AtelierCore"),
        .testTarget(name: "AtelierCoreTests", dependencies: ["AtelierCore"]),
    ]
)
