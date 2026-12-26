// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "ClutchFiles",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "ClutchFilesCore"),
        .executableTarget(name: "ClutchFiles", dependencies: ["ClutchFilesCore"]),
        .testTarget(name: "ClutchFilesCoreTests", dependencies: ["ClutchFilesCore"]),
    ],
    swiftLanguageModes: [.v5]
)
