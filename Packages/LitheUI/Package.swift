// swift-tools-version: 6.0
import PackageDescription

// The visual language and the string lookup, in one place every module can see.
//
// Outside the app target on purpose: the network module is a package too, and
// a package cannot reach into an app target. Living here, the card grammar and
// the .strings lookup are the same everywhere, so every page looks like one
// app. Pure decision logic worth testing (policies, layouts, carry-over rules)
// lives here as well, next to its tests.
let package = Package(
    name: "LitheUI",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LitheUI", targets: ["LitheUI"])
    ],
    targets: [
        .target(
            name: "LitheUI",
            path: "Sources/LitheUI",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "LitheUITests",
            dependencies: ["LitheUI"],
            path: "Tests/LitheUITests"
        ),
    ]
)
