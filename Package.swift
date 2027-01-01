// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "YouTubeDiscord",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "YouTubeDiscordCore", targets: ["Core"]),
        .executable(name: "YouTubeDiscord", targets: ["App"]),
        .executable(name: "YouTubeDiscordHelper", targets: ["Helper"]),
    ],
    targets: [
        .target(name: "Core"),
        .executableTarget(name: "App"),
        .executableTarget(name: "Helper", dependencies: ["Core"]),
        .testTarget(name: "CoreTests", dependencies: ["Core"]),
    ]
)
