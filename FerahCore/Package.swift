// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FerahCore",
    platforms: [.macOS("26.0")],
    products: [.library(name: "FerahCore", targets: ["FerahCore"])],
    targets: [
        .target(name: "FerahCore"),
        .testTarget(name: "FerahCoreTests", dependencies: ["FerahCore"]),
    ]
)
