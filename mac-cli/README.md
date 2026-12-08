# lunoamp CLI (macOS)

A command line music player for macOS, written in Swift. It reads the library
of Apple's Music app. Features land one step at a time; the first one is a
library report.

## Build and run

Needs macOS 13 or later and Xcode 16 (or its command line tools).

```sh
cd mac-cli
swift build
swift run lunoamp library report
```

The first run asks for access to **Media & Apple Music**. If it fails or
never asks, open System Settings > Privacy & Security > Media & Apple Music
and turn on your terminal app (Terminal, iTerm, VS Code...), then run it
again. macOS may ask again after each rebuild, because the binary changes.

## Library report

```sh
lunoamp library report              # text summary
lunoamp library report --top 25     # longer top lists
lunoamp library report --json       # machine readable, e.g. > report.json
lunoamp library report --all-media  # include videos, podcasts, audiobooks
lunoamp library report --no-playlists
```

It shows:

- Counts of songs, albums, artists, genres and playlists, total play time and
  size on disk.
- Where the songs are: local files, downloaded Apple Music tracks, cloud only,
  and files the library points at that are missing.
- Top artists, top genres, most played songs, and file kinds.
- Every playlist with its song count and length.

## How it works

- [swift-argument-parser](https://github.com/apple/swift-argument-parser) for
  the commands, options and help text.
- Apple's `iTunesLibrary` framework (`ITLibrary`) to read the Music app's
  library. It is read only and works from a plain command line binary, unlike
  MusicKit, which needs a signed app.
- `Sources/LunoampCLI/Info.plist` is linked into the binary. macOS needs its
  `NSAppleMusicUsageDescription` before it will hand over the library.

## Plan

1. **Library report.** Done in this step.
2. **Browse and search.** List and search songs, albums, artists and
   playlists from the terminal.
3. **Playlists.** Create, edit and export playlists.
4. **Playback.** Play songs and playlists. Likely by telling the Music app
   what to play (AppleScript), which works for Apple Music tracks too.
5. **Themes.** Colour themes for the terminal output.

There is no EQ in the plan: Apple Music tracks are DRM protected, so no third
party app can change how they sound.
