// swift-tools-version: 6.0
// Copyright 2026 Tockslip Contributors
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

let package = Package(
    name: "Tockslip",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "TockslipCore", targets: ["TockslipCore"]),
        .executable(name: "Tockslip", targets: ["TockslipApp"])
    ],
    targets: [
        .target(
            name: "TockslipCore",
            path: "Sources/TockslipCore"
        ),
        .executableTarget(
            name: "TockslipApp",
            dependencies: ["TockslipCore"],
            path: "Sources/TockslipApp"
        ),
        .testTarget(
            name: "TockslipTests",
            dependencies: ["TockslipCore"],
            path: "Tests/TockslipTests"
        )
    ]
)
