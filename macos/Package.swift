// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "novrin-floor-plan",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../novrin-kit")],
    targets: [
        .target(name: "FloorCore"),
        .executableTarget(name: "NovrinFloorPlan", dependencies: [
            "FloorCore", .product(name: "NovrinKit", package: "novrin-kit"), .product(name: "NovrinUI", package: "novrin-kit"),
        ]),
        .testTarget(name: "FloorCoreTests", dependencies: ["FloorCore"]),
        .testTarget(name: "NovrinFloorPlanTests", dependencies: ["NovrinFloorPlan"]),
    ],
    swiftLanguageModes: [.v6]
)
