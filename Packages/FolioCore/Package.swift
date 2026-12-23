// swift-tools-version: 6.2

import PackageDescription

let settings: [SwiftSetting] = [.enableUpcomingFeature("NonisolatedNonsendingByDefault")]

let package = Package(
    name: "FolioCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "FolioCore", targets: ["FolioCore"])],
    targets: [
        .target(name: "FolioCore", swiftSettings: settings),
        .testTarget(name: "FolioCoreTests", dependencies: ["FolioCore"], swiftSettings: settings),
    ]
)
