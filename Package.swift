// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BarTidy",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "BarTidyCore", targets: ["BarTidyCore"]),
        .executable(name: "BarTidy", targets: ["BarTidy"])
    ],
    targets: [
        .target(
            name: "BarTidyCore",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "BarTidy",
            dependencies: ["BarTidyCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "BarTidySelfTest",
            dependencies: ["BarTidyCore"]
        ),
        .testTarget(
            name: "BarTidyCoreTests",
            dependencies: ["BarTidyCore"]
        )
    ]
)
