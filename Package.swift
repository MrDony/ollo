
 // swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ollo",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Ollo", targets: ["Ollo"])
    ],
    targets: [
        .executableTarget(
            name: "Ollo",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "OlloTests",
            dependencies: ["Ollo"]
        ),
    ]
)
