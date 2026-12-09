// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HelpMac",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "HelpMac",
            path: "Sources/HelpMac"
        )
    ]
)
