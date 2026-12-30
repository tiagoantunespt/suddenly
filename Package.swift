// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Suddenly",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Suddenly", targets: ["Suddenly"]),
        .executable(name: "suddenly-cli", targets: ["suddenly-cli"]),
        .library(name: "ComicCore", targets: ["ComicCore"]),
    ],
    targets: [
        .target(name: "ComicCore", resources: [.copy("Resources/Fonts")]),
        .executableTarget(name: "Suddenly", dependencies: ["ComicCore"]),
        .executableTarget(name: "suddenly-cli", dependencies: ["ComicCore"]),
        .executableTarget(name: "artwork", dependencies: ["ComicCore"], path: "Tools/artwork"),
        .testTarget(name: "ComicCoreTests", dependencies: ["ComicCore"]),
    ],
    swiftLanguageModes: [.v5]
)
