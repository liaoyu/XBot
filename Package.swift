// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "XBot",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "XBot", targets: ["XBot"])
    ],
    targets: [
        .target(
            name: "XBotCore",
            path: "Sources/Core"
        ),
        .executableTarget(
            name: "XBot",
            dependencies: ["XBotCore"],
            path: "Sources",
            exclude: ["Info.plist", "Core"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ImageIO"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("UserNotifications")
            ]
        ),
        .executableTarget(
            name: "XBotCoreTests",
            dependencies: ["XBotCore"],
            path: "Tests/XBotCoreTests"
        )
    ]
)
