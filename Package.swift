// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HeyClaude",
    platforms: [.macOS("26.0")],
    targets: [
        .target(
            name: "CSherpa",
            linkerSettings: [
                .unsafeFlags(["-LVendor/lib", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
                .linkedLibrary("sherpa-onnx-c-api"),
                .linkedLibrary("onnxruntime"),
            ]),
        .target(name: "WakeCore", dependencies: ["CSherpa"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "HeyClaude", dependencies: ["WakeCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "wakecheck", dependencies: ["WakeCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
