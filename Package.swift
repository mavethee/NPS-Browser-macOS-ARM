// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "NPSBrowser",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "NPSCore",
            targets: ["NPSCore"]
        ),
        .executable(
            name: "NPSBrowser",
            targets: ["NPSBrowser"]
        )
    ],
    targets: [
        .target(
            name: "NPSCore",
            path: "Sources/NPSCore"
        ),
        .executableTarget(
            name: "NPSBrowser",
            dependencies: ["NPSCore"],
            path: "Sources/NPSBrowser",
            resources: [
                .copy("Resources/pkg2zip"),
                .copy("Resources/no-image.png"),
                .process("Resources/en.lproj"),
                .process("Resources/pl.lproj"),
                .process("Resources/zh-Hans.lproj")
            ]
        ),
        .testTarget(
            name: "NPSCoreTests",
            dependencies: ["NPSCore"],
            path: "Tests/NPSCoreTests"
        )
    ]
)
