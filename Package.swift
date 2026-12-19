// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ShibaNotch",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "NotchCore", targets: ["NotchCore"]),
        .executable(name: "ShibaNotch", targets: ["ShibaNotch"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0"),
    ],
    targets: [
        .target(name: "NotchCore"),
        .executableTarget(
            name: "ShibaNotch",
            dependencies: [
                "NotchCore",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            linkerSettings: [
                .linkedFramework("Carbon"),
                // scripts/bundle-app.sh puts Sparkle.framework there; SwiftPM adds no such path.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .testTarget(name: "NotchCoreTests", dependencies: ["NotchCore"]),
    ],
    swiftLanguageModes: [.v6]
)
