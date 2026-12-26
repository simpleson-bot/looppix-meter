// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "LooppixMeter", platforms: [.macOS(.v14)], products: [
    .executable(name: "LooppixMeter", targets: ["LooppixMeter"])
], targets: [
    .target(name: "MeterCore"),
    .executableTarget(name: "LooppixMeter", dependencies: ["MeterCore"]),
    .testTarget(name: "MeterCoreTests", dependencies: ["MeterCore"], resources: [.copy("Fixtures")])
])
