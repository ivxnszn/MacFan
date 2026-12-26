// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacFanCore",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "MacFanCore", targets: ["MacFanCore"])
    ],
    targets: [
        .target(
            name: "MacFanCore",
            path: "MacFan",
            exclude: [
                "App",
                "Services",
                "UI",
                "Resources",
                "Shared/MacFanHelperProtocol.swift"
            ],
            sources: [
                "Domain",
                "Shared/FanControlSafety.swift",
                "Shared/HelperClientRequirement.swift",
                "Shared/SystemText.swift"
            ]
        ),
        .testTarget(
            name: "MacFanCoreTests",
            dependencies: ["MacFanCore"],
            path: "Tests/MacFanCoreTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
