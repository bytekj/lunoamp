# LunoampKit

The music library shared by the lunoamp apps: the Mac command line player in
[`mac-cli/`](../mac-cli/) today, and the iPhone app later.

It holds everything that doesn't depend on where the music comes from:

| File | What it is |
| --- | --- |
| `Models.swift` | `LibrarySong` and `LibraryPlaylist` |
| `SongLibrary.swift` | `SongLibrary`, the interface for reading songs and playlists, and `InMemorySongLibrary` for tests and previews |
| `Playback.swift` | `PlaybackState` and `PlaybackController`, the interface for playing, pausing and skipping |
| `PlayQueue.swift` | lunoamp's own queue (playlist, all songs or radio) and `RadioBuilder`, the radio made from your library |

Each app plugs in its own source and player:

- **Mac**: the Music app's library through Apple's `iTunesLibrary` framework,
  and playback through AppleScript (`mac-cli/Sources/LunoampCLI/TUI/LibraryStore.swift`
  and `MusicController.swift`).
- **iPhone (planned)**: MusicKit, which works on iPhone and in signed apps.
  `iTunesLibrary` and AppleScript don't exist on iOS.

The types are named `LibrarySong`, `LibraryPlaylist` and `SongLibrary` so they
don't clash with MusicKit's `Song`, `Playlist` and `MusicLibrary`.

## Build and test

LunoampKit has no dependencies and no Apple-only code, so it builds on macOS,
iOS and Linux:

```sh
cd LunoampKit
swift build
swift test
```
