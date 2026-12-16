// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TRanslate",
    platforms: [.macOS(.v15)],
    targets: [
        // Moteur : OCR, regroupement en paragraphes, rendu, mises à jour.
        .target(name: "TRCore"),
        // L'app de barre des menus.
        .executableTarget(name: "TRanslate", dependencies: ["TRCore"]),
        // Outil de dev : traduit un PNG en ligne de commande (non distribué).
        .executableTarget(name: "tr-render", dependencies: ["TRCore"]),
        .testTarget(name: "TRCoreTests", dependencies: ["TRCore"]),
    ],
    swiftLanguageModes: [.v5]
)
