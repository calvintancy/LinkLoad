// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "LinkLoad",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "LinkLoad", targets: ["LinkLoad"]),
    ],
    targets: [
        .target(name: "LinkLoadCore"),
        .executableTarget(
            name: "LinkLoad",
            dependencies: ["LinkLoadCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("Network"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("SystemConfiguration"),
            ]
        ),
        .testTarget(
            name: "LinkLoadCoreTests",
            dependencies: ["LinkLoadCore"]
        ),
    ]
)
