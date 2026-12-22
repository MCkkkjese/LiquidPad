// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LiquidPad",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .executable(name: "LiquidPad", targets: ["LiquidPad"])
    ],
    targets: [
        .executableTarget(
            name: "LiquidPad",
            path: "Sources/LiquidPad",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ApplicationServices")
            ]
        )
    ]
)
