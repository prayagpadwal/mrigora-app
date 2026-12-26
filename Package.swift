// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Mrigora",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Mrigora", targets: ["MrigoraApp"]),
        .library(name: "MrigoraCore", targets: ["MrigoraCore"]),
    ],
    targets: [
        .target(name: "MrigoraCore"),
        .executableTarget(name: "MrigoraApp", dependencies: ["MrigoraCore"]),
        .testTarget(name: "MrigoraCoreTests", dependencies: ["MrigoraCore"]),
    ]
)
