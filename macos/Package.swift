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
        .target(
            name: "CWipaCore",
            path: "Sources/CWipaCore",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "Wipa",
            dependencies: ["CWipaCore"],
            path: "Sources/Wipa",
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .unsafeFlags(["-L../shared/core/target/release", "-lwipa_core_ffi"]),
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
