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
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1")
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
            dependencies: ["BarTidyCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [
                // build-app.sh puts Sparkle.framework there.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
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
