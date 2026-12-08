# lunoamp CLI (macOS)

A command line music player for macOS, written in Swift. This folder is only a
scaffold for now: the binary prints help and nothing else. Features land one
step at a time.

## Build and run

Needs macOS 13 or later and Xcode 15 (or the Swift 5.9 command line tools).

```sh
cd mac-cli
swift build
swift run lunoamp --help
```

## Plan

1. **Local playback.** Play a file or folder with `AVAudioEngine` and
   `AVAudioPlayerNode`; pause, seek, next and previous from the keyboard.
2. **9-band EQ.** An `AVAudioUnitEQ` with 9 parametric bands (for example
   63, 125, 250, 500 Hz, 1, 2, 4, 8, 16 kHz), plus presets and a preamp,
   shown as a text slider view in the terminal.
3. **Library.** Scan folders into a small local database (songs, albums,
   artists, genres), with search.
4. **Playlists.** Create, edit, reorder and play playlists, saved as JSON or
   M3U so they are easy to share.
5. **Apple Music (optional).** Browse and search your Apple Music library and
   catalog with MusicKit for Swift, and play through `ApplicationMusicPlayer`.
6. **Themes.** Colour themes for the terminal UI, kept separate from the code.

## Known limit: EQ and Apple Music

No third party app can apply its own EQ to Apple Music streams. The audio is
DRM protected and MusicKit plays it through a system player that apps cannot
tap into, so the 9-band EQ here will only work on local files (MP3, AAC,
ALAC, FLAC, WAV and similar).

The only way to EQ Apple Music would be a system wide audio driver (a virtual
output device that processes everything the Mac plays). That is a much larger
project and is out of scope unless we decide otherwise later.
