// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "LooppixMeter", platforms: [.macOS(.v14)], products: [
    .executable(name: "LooppixMeter", targets: ["LooppixMeter"])
], targets: [
    // Assets/place-names.json lies outside the target, so it is no SwiftPM resource: build.sh copies it into the app,
    // and debug builds (`swift test`, `swift run`) read it from the source folder. See PlaceNames.swift.
    .target(name: "MeterCore"),
    .executableTarget(name: "LooppixMeter", dependencies: ["MeterCore"]),
    .testTarget(name: "MeterCoreTests", dependencies: ["MeterCore"], resources: [.copy("Fixtures")])
])
