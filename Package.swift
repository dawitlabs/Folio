// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Folio",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "Folio", targets: ["Folio"])],
    dependencies: [
        .package(path: "Packages/FolioCore"),
        .package(url: "https://github.com/weichsel/ZIPFoundation", from: "0.9.21"),
    ],
    targets: [
        .target(
            name: "Folio",
            dependencies: ["FolioCore", "ZIPFoundation"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            ],
            linkerSettings: [
                // xtool passes the deployment target as the SDK version, so iOS draws old-style bars without this.
                .unsafeFlags(["-platform_version", "ios", "17.0", "27.1"].flatMap { ["-Xlinker", $0] }),
            ]
        ),
    ]
)
