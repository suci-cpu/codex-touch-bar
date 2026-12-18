// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CodexTouchBar",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "CodexTouchBar", targets: ["CodexTouchBar"]),
        .library(name: "AgentStatusCore", targets: ["AgentStatusCore"])
    ],
    targets: [
        .target(name: "AgentStatusCore"),
        .executableTarget(
            name: "CodexTouchBar",
            dependencies: ["AgentStatusCore"],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .testTarget(
            name: "CodexTouchBarTests",
            dependencies: ["CodexTouchBar", "AgentStatusCore"],
            linkerSettings: [.linkedLibrary("sqlite3")]
        )
    ]
)
