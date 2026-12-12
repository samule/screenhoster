// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ScreenHoster",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ScreenHoster",
            path: "Sources/ScreenHoster"
        )
    ]
)
