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
    // Offers new versions of the app, and installs them. An exact version, so a new one is somebody's decision.
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1")],
    targets: [
        .target(name: "ComicCore", resources: [.copy("Resources/Fonts")]),
        .executableTarget(
            name: "Suddenly", dependencies: ["ComicCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .executableTarget(name: "suddenly-cli", dependencies: ["ComicCore"]),
        .executableTarget(name: "artwork", dependencies: ["ComicCore"], path: "Tools/artwork"),
        .testTarget(name: "ComicCoreTests", dependencies: ["ComicCore"]),
    ],
    swiftLanguageModes: [.v5]
)
