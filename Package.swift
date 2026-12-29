// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TorliStats",
    defaultLocalization: "en",
    platforms: [
        .macOS("15.0")
    ],
    products: [
        .executable(name: "TorliStats", targets: ["TorliStatsCommunity"]),
        .library(name: "TorliStatsCore", targets: ["TorliStats"]),
        .executable(name: "TorliStatsHelper", targets: ["TorliStatsHelper"])
    ],
    targets: [
        .target(name: "CZstd"),
        .target(name: "CNVMeSMART"),
        .executableTarget(name: "TorliStatsCommunity", dependencies: ["TorliStats"]),
        .testTarget(
            name: "TorliStatsTests",
            dependencies: ["TorliStats", "TorliStatsShared"]
        ),
        .target(
            name: "TorliStatsShared",
            path: "Sources/TorliStatsShared"
        ),
        .target(
            name: "TorliStats",
            dependencies: ["TorliStatsShared", "CZstd", "CNVMeSMART"],
            path: "Sources/TorliStats",
            resources: [
                .process("NotesResources"),
                .process("StatsResources")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Security"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "TorliStatsHelper",
            dependencies: ["TorliStatsShared"],
            path: "Sources/TorliStatsHelper",
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        )
    ]
)
