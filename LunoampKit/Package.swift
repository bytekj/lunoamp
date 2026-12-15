// swift-tools-version:5.9
import PackageDescription

// LunoampKit is the music library shared by the lunoamp apps: the Mac command
// line player today, and the iPhone app later. It has no dependencies and no
// platform-specific code, so it builds and tests on macOS, iOS and Linux.
// Each app plugs in its own way of reading songs and controlling playback
// through the SongLibrary and PlaybackController protocols.
let package = Package(
    name: "LunoampKit",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        .library(name: "LunoampKit", targets: ["LunoampKit"])
    ],
    targets: [
        .target(name: "LunoampKit"),
        .testTarget(name: "LunoampKitTests", dependencies: ["LunoampKit"]),
    ]
)
