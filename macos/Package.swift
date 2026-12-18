// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Wipa",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Wipa", targets: ["Wipa"])
    ],
    targets: [
        .executableTarget(
            name: "Wipa",
            path: "Sources/Wipa",
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Speech"),
                .linkedFramework("Carbon"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("CoreMedia")
            ]
        ),
        .testTarget(
            name: "WipaTests",
            dependencies: ["Wipa"],
            path: "Tests/WipaTests"
        )
    ]
)
