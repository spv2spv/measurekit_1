// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MeasureKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "MeasureKitCore", targets: ["MeasureKitCore"]),
        .library(name: "MeasureKitBLE", targets: ["MeasureKitBLE"]),
    ],
    targets: [
        .target(name: "MeasureKitCore"),
        .target(name: "MeasureKitBLE", dependencies: ["MeasureKitCore"]),
        .testTarget(name: "MeasureKitCoreTests", dependencies: ["MeasureKitCore"]),
    ]
)
