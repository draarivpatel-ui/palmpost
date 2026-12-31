// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "Palmpost",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PadEngine", targets: ["PadEngine"]),
    ],
    targets: [
        // Pure logic. Knows nothing about AppKit, the trackpad or the system.
        .target(name: "PadEngine"),
        // Joins the engine to the Mac through protocols, with stand-ins for every one of them.
        .target(name: "PadKit", dependencies: ["PadEngine"]),
        // The real trackpad, keys, volume, brightness and so on. Tests never link it.
        .target(name: "PadMac", dependencies: ["PadKit"]),
        // The display and the settings. Draws from plain values, so pictures of it need no trackpad.
        .target(name: "PadUI", dependencies: ["PadKit"], resources: [.copy("Resources/PalmpostSign.ttf")]),
        .executableTarget(name: "Palmpost", dependencies: ["PadUI", "PadMac"]),
        .testTarget(name: "PadEngineTests", dependencies: ["PadEngine"]),
        .testTarget(name: "PadKitTests", dependencies: ["PadKit"]),
        .testTarget(name: "PadUITests", dependencies: ["PadUI"]),
    ]
)
