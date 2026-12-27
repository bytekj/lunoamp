# lunoamp

A simple, themeable music player with a library, playlists and a 9-band EQ.

| Folder | What it is |
| --- | --- |
| [`LunoampKit/`](LunoampKit/) | The shared music library (Swift package): songs, playlists, search, playlist editing and export, play queue, radio, and the interfaces each app plugs its music source and player into |
| [`mac-cli/`](mac-cli/) | Command line player for macOS (Swift): full screen player, search, playlist editing and export, and library report. Uses LunoampKit |
| [`ios-app/`](ios-app/) | iPhone app (SwiftUI, first version): songs, playlists, search and playback from the iPhone's Music library, with HTML/CSS themes. Uses LunoampKit. [How to run it](ios-app/README.md), [themes](ios-app/Lunoamp.swiftpm/App/Themes/README.md) |

## Quick start (Mac player)

```sh
xcode-select --install          # only if `swift --version` fails
cd mac-cli                      # inside the cloned repo or the unzipped lunoamp-main folder
swift build -c release
.build/release/lunoamp
```

Full steps, including downloading the ZIP without git, permissions and keys:
[mac-cli/README.md](mac-cli/README.md#how-to-run-it).
