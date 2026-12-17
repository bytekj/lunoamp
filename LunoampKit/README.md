# LunoampKit

The music library shared by the lunoamp apps: the Mac command line player in
[`mac-cli/`](../mac-cli/) today, and the iPhone app later.

It holds everything that doesn't depend on where the music comes from:

| File | What it is |
| --- | --- |
| `Models.swift` | `LibrarySong` and `LibraryPlaylist` |
| `SongLibrary.swift` | `SongLibrary`, the interface for reading songs and playlists, and `InMemorySongLibrary` for tests and previews |
| `Playback.swift` | `PlaybackState` and `PlaybackController`, the interface for playing, pausing and skipping |
| `PlayQueue.swift` | lunoamp's own queue (playlist, all songs, search results or radio) and `RadioBuilder`, the radio made from your library |
| `Search.swift` | `SearchQuery` (words, quotes and `artist:` style filters), `SearchResults`, the `SongSearch` interface and `LibrarySearch`, which searches any `SongLibrary` |
| `PlaylistEditing.swift` | `PlaylistEditor`, the interface for creating and changing playlists; `PlaylistChangePlan`, which turns any edit into removes plus adds at the end; `PlaylistEdits`, `PlaylistLookup` and `InMemoryPlaylistEditor` |
| `PlaylistExport.swift` | Export a playlist as M3U8 or JSON |

Each app plugs in its own source and player:

- **Mac**: the Music app's library through Apple's `iTunesLibrary` framework,
  and playback and playlist changes through AppleScript
  (`mac-cli/Sources/LunoampCLI/TUI/LibraryStore.swift`, `MusicController.swift`
  and `MusicPlaylistEditor.swift`).
- **iPhone (planned)**: MusicKit, which works on iPhone and in signed apps.
  A MusicKit backend would implement `SongLibrary`, `PlaybackController`,
  `PlaylistEditor` and, if it uses Apple's catalog search, `SongSearch`.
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
