// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ShibaNotch",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "NotchCore", targets: ["NotchCore"]),
        .executable(name: "ShibaNotch", targets: ["ShibaNotch"]),
    ],
    targets: [
        .target(name: "NotchCore"),
        .executableTarget(
            name: "ShibaNotch",
            dependencies: ["NotchCore"],
            linkerSettings: [.linkedFramework("Carbon")]
        ),
        .testTarget(name: "NotchCoreTests", dependencies: ["NotchCore"]),
    ],
    swiftLanguageModes: [.v6]
)
