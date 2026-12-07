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
        .library(name: "MeasureKitProbes", targets: ["MeasureKitProbes"]),
    ],
    targets: [
        .target(name: "MeasureKitCore"),
        .target(name: "MeasureKitBLE", dependencies: ["MeasureKitCore"]),
        .target(name: "MeasureKitProbes", dependencies: ["MeasureKitCore", "MeasureKitBLE"]),
        .testTarget(name: "MeasureKitCoreTests", dependencies: ["MeasureKitCore"]),
        .testTarget(
            name: "MeasureKitProbesTests",
            dependencies: ["MeasureKitCore", "MeasureKitBLE", "MeasureKitProbes"]
        ),
    ]
)
