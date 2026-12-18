// swift-tools-version: 5.9

// The lunoamp iPhone app, as an Xcode app package: open Lunoamp.swiftpm in
// Xcode and press Run. Xcode may rewrite this file when you change the app's
// settings (team, version, icon); that's fine, keep the dependency on
// LunoampKit and the media library capability.

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Lunoamp",
    platforms: [
        .iOS("16.0")
    ],
    products: [
        .iOSApplication(
            name: "Lunoamp",
            targets: ["App"],
            // Change this if Xcode says the ID is taken: it must be unique to your Apple ID.
            bundleIdentifier: "io.github.bytekj.lunoamp",
            displayVersion: "0.1.0",
            bundleVersion: "1",
            accentColor: .presetColor(.orange),
            supportedDeviceFamilies: [
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait
            ],
            capabilities: [
                // iOS asks for this before the app may read the Music library.
                .mediaLibrary(purposeString: "lunoamp lists and plays the songs and playlists in your Music library.")
            ]
        )
    ],
    dependencies: [
        // The shared music library, also used by the Mac player.
        .package(path: "../../LunoampKit")
    ],
    targets: [
        .executableTarget(
            name: "App",
            dependencies: [
                .product(name: "LunoampKit", package: "LunoampKit")
            ],
            path: "App",
            // The HTML themes, kept as a folder so each theme's files stay together.
            resources: [
                .copy("Themes")
            ]
        )
    ]
)
