// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EdgePilot",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "EdgePilot", targets: ["EdgePilot"])],
    targets: [
        .executableTarget(name: "EdgePilot"),
        .testTarget(name: "EdgePilotTests", dependencies: ["EdgePilot"])
    ]
)
