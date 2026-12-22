// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Aside",
    platforms: [.macOS(.v15)],
    targets: [
        // Model, storage and document operations. No UI dependencies.
        .target(name: "AsideCore"),
        // Editor, windows and views.
        .target(name: "AsideKit", dependencies: ["AsideCore"]),
        // App entry point.
        .executableTarget(name: "Aside", dependencies: ["AsideKit"]),
        // WidgetKit extension: scripts/build.sh packages it as an .appex.
        .executableTarget(
            name: "AsideWidget",
            dependencies: ["AsideCore"],
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]
        ),
        .testTarget(name: "AsideCoreTests", dependencies: ["AsideCore"]),
        .testTarget(name: "AsideKitTests", dependencies: ["AsideKit"]),
    ],
    swiftLanguageModes: [.v5]
)
