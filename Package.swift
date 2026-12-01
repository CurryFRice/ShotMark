// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ShotMark",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "ShotMark", targets: ["ShotMark"])
    ],
    targets: [
        .target(
            name: "OCRCore",
            path: "Sources/OCRCore",
            publicHeadersPath: "include",
            cxxSettings: [
                .unsafeFlags(["-std=c++17"])
            ]
        ),
        .executableTarget(
            name: "ShotMark",
            dependencies: ["OCRCore"],
            path: "Sources/ShotMark",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ],
    cxxLanguageStandard: .cxx17
)
