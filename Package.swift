// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StrongCsvParser",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(name: "StrongCsvParser", targets: ["StrongCsvParser"])
    ],
    targets: [
        .target(name: "StrongCsvParser"),
        .testTarget(
            name: "StrongCsvParserTests",
            dependencies: ["StrongCsvParser"],
            resources: [.process("Resources")]
        ),
    ]
)
