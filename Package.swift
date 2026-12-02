// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "qyi",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "Qyi", targets: ["QyiApp"])],
    targets: [
        .target(name: "QyiCore"),
        .executableTarget(name: "QyiApp", dependencies: ["QyiCore"]),
        .testTarget(name: "QyiCoreTests", dependencies: ["QyiCore"]),
        .testTarget(name: "QyiAppTests", dependencies: ["QyiApp"])
    ]
)
