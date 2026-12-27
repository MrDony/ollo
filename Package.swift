
 // swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ollo",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Ollo", targets: ["Ollo"]),
        .executable(name: "ollo-cli", targets: ["OlloCLI"]),
    ],
    targets: [
        .executableTarget(
            name: "Ollo",
            resources: [
                .process("Resources")
            ]
        ),
        // Command line client for the running app. Named ollo-cli because a binary
        // named "ollo" would collide with "Ollo" on case-insensitive volumes.
        .executableTarget(name: "OlloCLI"),
        .testTarget(
            name: "OlloTests",
            dependencies: ["Ollo", "OlloCLI"]
        ),
    ]
)
