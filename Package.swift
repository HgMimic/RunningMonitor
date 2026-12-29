// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "MonitorCore", platforms: [.macOS(.v14)], targets: [
    .target(name: "MonitorCore", path: "RunningMonitor/Core"),
    .testTarget(name: "CoreTests", dependencies: ["MonitorCore"], path: "Tests")
])
