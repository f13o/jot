// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JotsViewer",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "JotsViewer", targets: ["JotsViewer"])],
    targets: [.executableTarget(name: "JotsViewer")]
)
