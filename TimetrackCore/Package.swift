// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TimetrackCore",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "TimetrackCore", targets: ["TimetrackCore"]),
        .library(name: "TimetrackDemoData", targets: ["TimetrackDemoData"]),
    ],
    targets: [
        // Domain behaviour. Public API is the primary test seam.
        .target(name: "TimetrackCore"),
        .testTarget(name: "TimetrackCoreTests", dependencies: ["TimetrackCore"], resources: [.copy("Stores")]),

        // Demo data of isolated runs.
        .target(name: "TimetrackDemoData", dependencies: ["TimetrackCore"]),
        .testTarget(name: "TimetrackDemoDataTests", dependencies: ["TimetrackDemoData"]),
    ]
)
