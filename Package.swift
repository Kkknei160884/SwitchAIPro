// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwitchAIPro",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "SwitchAIPro", targets: ["SwitchAIPro"])
    ],
    targets: [
        .executableTarget(
            name: "SwitchAIPro",
            path: "Sources/SwitchAIPro",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("UserNotifications")
            ]
        )
    ],
    swiftLanguageModes: [.v5]
)
