// swift-tools-version:5.9
// Chủ sở hữu: lead.
import PackageDescription

let package = Package(
    name: "NoizeKit",
    defaultLocalization: "vi",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "NoizeDSP", targets: ["NoizeDSP"]),
        .library(name: "NoizeCore", targets: ["NoizeCore"]),
        .library(name: "NoizeAudio", targets: ["NoizeAudio"]),
    ],
    targets: [
        .target(name: "CNoizeAtomics"),
        .target(name: "NoizeDSP", dependencies: ["CNoizeAtomics"]),
        .target(name: "NoizeCore", resources: [.process("Resources")]),
        .target(name: "NoizeAudio", dependencies: ["NoizeDSP", "NoizeCore"], resources: [.copy("Resources/Recordings")]),
        .testTarget(name: "NoizeDSPTests", dependencies: ["NoizeDSP"]),
        .testTarget(name: "NoizeCoreTests", dependencies: ["NoizeCore"]),
        .testTarget(name: "NoizeAudioTests", dependencies: ["NoizeAudio", "NoizeDSP", "NoizeCore"]),
        .testTarget(name: "NoizeToolsTests", dependencies: ["NoizeDSP", "NoizeCore", "NoizeAudio"]),
    ]
)
