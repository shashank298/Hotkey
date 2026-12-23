// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Hotkey", platforms: [.macOS(.v13)], targets: [
    .target(name: "Bindings"),
    .executableTarget(name: "Hotkey", dependencies: ["Bindings"]),
    .testTarget(name: "BindingsTests", dependencies: ["Bindings"])
])
