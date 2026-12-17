// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "lunoamp-cli",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "lunoamp", targets: ["LunoampCLI"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.3.0"),
        // The shared music library, also meant for the iPhone app.
        .package(path: "../LunoampKit"),
    ],
    targets: [
        .executableTarget(
            name: "LunoampCLI",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "LunoampKit", package: "LunoampKit"),
            ],
            path: "Sources/LunoampCLI",
            exclude: ["Info.plist"],
            linkerSettings: [
                .linkedFramework("iTunesLibrary"),
                // Embed Info.plist in the binary. macOS needs its
                // NSAppleMusicUsageDescription before it lets us read the
                // Music library; without it the process is killed.
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Sources/LunoampCLI/Info.plist",
                ]),
            ]
        )
    ]
)
