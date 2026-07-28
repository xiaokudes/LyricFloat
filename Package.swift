// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "LyricFloat",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "LyricFloat", targets: ["LyricFloat"])
    ],
    targets: [
        .executableTarget(
            name: "LyricFloat",
            path: "Sources/LyricFloat",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
