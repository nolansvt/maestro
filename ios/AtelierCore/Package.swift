// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AtelierCore",
    defaultLocalization: "fr",
    platforms: [.iOS(.v18), .macOS(.v15)],
    // Un seul produit pour les deux modules : l'app n'a qu'une dépendance à déclarer.
    products: [.library(name: "AtelierCore", targets: ["AtelierCore", "MaestroSSH"])],
    dependencies: [
        .package(url: "https://github.com/apple/swift-nio-ssh.git", .upToNextMinor(from: "0.15.5")),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.81.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", "3.12.0"..<"6.0.0"),
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", .upToNextMinor(from: "1.99.6")),
    ],
    targets: [
        .target(name: "AtelierCore"),
        .target(name: "MaestroSSH", dependencies: [
            .product(name: "NIOSSH", package: "swift-nio-ssh"),
            .product(name: "NIOCore", package: "swift-nio"),
            .product(name: "NIOPosix", package: "swift-nio"),
            .product(name: "Crypto", package: "swift-crypto"),
            .product(name: "SwiftTerm", package: "SwiftTerm", condition: .when(platforms: [.iOS])),
        ]),
        .testTarget(name: "MaestroSSHTests", dependencies: ["MaestroSSH"]),
        .testTarget(name: "AtelierCoreTests", dependencies: ["AtelierCore"]),
    ]
)
