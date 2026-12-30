// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SleepCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "SleepCore", targets: ["SleepCore"]),
    ],
    targets: [
        .target(name: "SleepCore"),
        .testTarget(name: "SleepCoreTests", dependencies: ["SleepCore"]),
    ]
)
