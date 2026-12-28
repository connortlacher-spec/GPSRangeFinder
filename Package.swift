// swift-tools-version:5.9
// Exposes the app's pure-Swift Core (distance math, OSM parsing, hole tracking, scoring) as a
// package so it can be unit-tested with `swift test` on macOS or Linux, without a simulator.
// The iOS app itself is built from GPSRangeFinder.xcodeproj.
import PackageDescription

let package = Package(
    name: "RangeFinderCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "RangeFinderCore", targets: ["RangeFinderCore"])],
    targets: [
        .target(name: "RangeFinderCore", path: "GPSRangeFinder/Core"),
        .testTarget(
            name: "RangeFinderCoreTests",
            dependencies: ["RangeFinderCore"],
            path: "Tests/RangeFinderCoreTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
