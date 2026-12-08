# lunoamp

A simple, themeable music player with a library, playlists and a 9-band EQ.

| Folder | What it is |
| --- | --- |
| [`mac-cli/`](mac-cli/) | Command line player for macOS (Swift): full screen player and library report |

## Quick start (Mac player)

```sh
xcode-select --install          # only if `swift --version` fails
cd mac-cli                      # inside the cloned repo or the unzipped lunoamp-main folder
swift build -c release
.build/release/lunoamp
```

Full steps, including downloading the ZIP without git, permissions and keys:
[mac-cli/README.md](mac-cli/README.md#how-to-run-it).
