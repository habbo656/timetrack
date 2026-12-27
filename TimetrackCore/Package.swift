// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TimetrackCore",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "TimetrackCore", targets: ["TimetrackCore"]),
        .library(name: "TimetrackMockData", targets: ["TimetrackMockData"]),
    ],
    targets: [
        // Domain behaviour. Public API is the primary test seam.
        .target(name: "TimetrackCore"),
        .testTarget(name: "TimetrackCoreTests", dependencies: ["TimetrackCore"], resources: [.copy("Stores")]),

        // Demo data of isolated runs, and the value types the app's views use.
        .target(name: "TimetrackMockData"),
        .testTarget(name: "TimetrackMockDataTests", dependencies: ["TimetrackMockData"]),
    ]
)
