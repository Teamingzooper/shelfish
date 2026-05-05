// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Shelfish",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Shelfish", targets: ["Shelfish"])
    ],
    targets: [
        .executableTarget(
            name: "Shelfish",
            path: "Sources/Shelfish",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("StrictConcurrency")
            ]
        )
    ]
)
