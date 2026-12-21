// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Casper",
    platforms: [.macOS("27.0")],
    targets: [
        // Pure text and key logic, no UI. Everything here is unit tested.
        .target(name: "CasperCore"),
        .executableTarget(name: "Casper", dependencies: ["CasperCore"],
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "CasperCoreTests", dependencies: ["CasperCore"]),
    ]
)
