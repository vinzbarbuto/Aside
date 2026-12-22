// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Foglio",
    platforms: [.macOS(.v15)],
    targets: [
        // Modello, salvataggio e operazioni sul documento. Nessuna dipendenza dalla UI.
        .target(name: "FoglioCore"),
        // Editor, finestre e viste.
        .target(name: "FoglioKit", dependencies: ["FoglioCore"]),
        // Punto d'ingresso dell'app.
        .executableTarget(name: "Foglio", dependencies: ["FoglioKit"]),
        // Estensione WidgetKit: scripts/build.sh la impacchetta come .appex.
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
