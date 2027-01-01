// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SillageKit",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: [.library(name: "SillageKit", targets: ["SillageKit"])],
    targets: [
        .target(name: "SillageKit"),
        .executableTarget(name: "sillage-samples", dependencies: ["SillageKit"]),
        .testTarget(name: "SillageKitTests", dependencies: ["SillageKit"]),
    ]
)
