// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Clipdeck",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Clipdeck"),
        .testTarget(name: "ClipdeckTests", dependencies: ["Clipdeck"])
    ]
)
