// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "apple-speech-synthesis-mcp",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "SpeechSynthesisMCPCore"),
        .executableTarget(
            name: "apple-speech-synthesis-mcp",
            dependencies: ["SpeechSynthesisMCPCore"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist",
                ])
            ]
        ),
        .testTarget(name: "SpeechSynthesisMCPCoreTests", dependencies: ["SpeechSynthesisMCPCore"]),
    ]
)
