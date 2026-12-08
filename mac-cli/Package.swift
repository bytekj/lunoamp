// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "lunoamp-cli",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "lunoamp", targets: ["LunoampCLI"])
    ],
    targets: [
        .executableTarget(name: "LunoampCLI", path: "Sources/LunoampCLI")
    ]
)
