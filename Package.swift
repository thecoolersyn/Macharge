// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Macharge",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MachargeCore", targets: ["MachargeCore"]),
        .executable(name: "Macharge", targets: ["Macharge"]),
        .executable(name: "macharge-helper", targets: ["macharge-helper"]),
    ],
    targets: [
        .target(
            name: "CSMC",
            publicHeadersPath: "include",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .target(
            name: "CPowerUI",
            publicHeadersPath: "include",
            linkerSettings: [.linkedFramework("Foundation")]
        ),
        .target(
            name: "MachargeCore",
            dependencies: ["CSMC", "CPowerUI"],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("Foundation"),
            ]
        ),
        .executableTarget(
            name: "Macharge",
            dependencies: ["MachargeCore"],
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .executableTarget(
            name: "macharge-helper",
            dependencies: ["CSMC"],
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .testTarget(
            name: "MachargeCoreTests",
            dependencies: ["MachargeCore"]
        ),
    ]
)
