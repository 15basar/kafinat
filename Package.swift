// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Kafinaat",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "KafinaatCore", targets: ["KafinaatCore"]),
        .executable(name: "Kafinaat", targets: ["Kafinaat"]),
        .executable(name: "ProcHarness", targets: ["ProcHarness"]),
    ],
    targets: [
        .target(
            name: "KafinaatCore",
            path: "Sources/KafinaatCore"
        ),
        .executableTarget(
            name: "Kafinaat",
            dependencies: ["KafinaatCore"],
            path: "Sources/Kafinaat",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
            ]
        ),
        .executableTarget(
            name: "ProcHarness",
            dependencies: ["KafinaatCore"],
            path: "Sources/ProcHarness"
        ),
    ],
    swiftLanguageModes: [.v6]
)
