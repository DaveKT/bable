// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "bable",
    platforms: [
        .macOS(.v15),
        .iOS(.v17),
    ],
    products: [
        .library(name: "BableCore", targets: ["BableCore"]),
        .executable(name: "bable", targets: ["bable"]),
        .executable(name: "BableApp", targets: ["BableApp"]),
    ],
    targets: [
        .target(name: "BableCore"),
        .executableTarget(name: "bable", dependencies: ["BableCore"]),
        .executableTarget(name: "BableApp", dependencies: ["BableCore"]),
        .testTarget(
            name: "BableCoreTests",
            dependencies: ["BableCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
