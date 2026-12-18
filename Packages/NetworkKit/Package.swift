// swift-tools-version: 6.0
import PackageDescription

// Lithe's DPI engine, its rules and its pages, kept as its own module rather
// than spread through the app target. It has its own `Log`, `Diagnostics` and
// settings model; a module boundary keeps those from colliding with the app's
// and keeps the engine's internals out of reach of the rest of the app.
let package = Package(
    name: "NetworkKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "NetworkKit", targets: ["NetworkKit"])
    ],
    dependencies: [
        // The card grammar and the string table. Before this the DPI half had
        // its own of both, which is why it looked like a different app.
        .package(path: "../LitheUI")
    ],
    targets: [
        .target(
            name: "NetworkKit",
            dependencies: [.product(name: "LitheUI", package: "LitheUI")],
            path: "Sources/NetworkKit",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // The engine is ours now, so it is ours to prove. The parser and the
        // fragmenter are pure functions over bytes and are tested as such; the
        // proxy itself is tested by talking to it.
        .testTarget(
            name: "NetworkKitTests",
            dependencies: ["NetworkKit"],
            path: "Tests/NetworkKitTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
