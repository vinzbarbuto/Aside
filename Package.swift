// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Foglio",
    platforms: [.macOS(.v15)],
    targets: [
        // Model, storage and document operations. No UI dependencies.
        .target(name: "FoglioCore"),
        // Editor, windows and views.
        .target(name: "FoglioKit", dependencies: ["FoglioCore"]),
        // App entry point.
        .executableTarget(name: "Foglio", dependencies: ["FoglioKit"]),
        // WidgetKit extension: scripts/build.sh packages it as an .appex.
        .executableTarget(
            name: "FoglioWidget",
            dependencies: ["FoglioCore"],
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]
        ),
        .testTarget(name: "FoglioCoreTests", dependencies: ["FoglioCore"]),
        .testTarget(name: "FoglioKitTests", dependencies: ["FoglioKit"]),
    ],
    swiftLanguageModes: [.v5]
)
