# lunoamp CLI (macOS)

A command line music player for macOS, written in Swift. It reads the library
of Apple's Music app and plays through the Music app, so Apple Music songs
work too.

## Build and run

Needs macOS 13 or later and Xcode 16 (or its command line tools).

```sh
cd mac-cli
swift build
swift run lunoamp                  # full screen player
swift run lunoamp library report   # text report
```

The first run asks for access to **Media & Apple Music**. If it fails or
never asks, open System Settings > Privacy & Security > Media & Apple Music
and turn on your terminal app (Terminal, iTerm, VS Code...), then run it
again. macOS may ask again after each rebuild, because the binary changes.

## Full screen player

Run `lunoamp` with no arguments. Tabs along the top, the list in the middle,
and the player bar at the bottom:

- **1 Now Playing**: the playlist that is playing, with the current song marked.
- **2 Playlists**: your playlists. Enter opens one, Enter on a song plays it.
- **3 Songs**: every song, by artist and album.
- **4 Library**: the library report.

Above the player bar, two LED meters show the left and right channels, green
to yellow to red with a held peak. **They are simulated**: a command line tool
can't easily read the Music app's audio, so the LEDs follow the song's
position with a beat and random movement. They move while playing, settle on
pause and drop to zero when stopped.

The player bar is colour coded: green ▶ PLAYING, yellow ‖ PAUSED,
red ■ STOPPED, grey when Music isn't open.

| Keys | What they do |
| --- | --- |
| Cmd/Option + ← → | Previous / next tab (also Tab, Shift+Tab, 1–4) |
| Cmd/Option + ↑ | Jump to Now Playing |
| Cmd/Option + ↓ | Focus the player bar: ← → previous/next song, ↑ or Esc back |
| ↑ ↓, Page Up/Down, g/G | Move in the list |
| Enter | Play song / open playlist |
| Esc or Backspace | Back out of a playlist |
| Space | Play / pause |
| n / p | Next / previous song |
| q | Quit |

### About Cmd + arrow keys

Most Mac terminals keep Cmd + arrows for themselves and never pass them to the
app, so lunoamp accepts **Option + arrows** as well:

- **Ghostty, kitty, WezTerm**: Cmd + arrows reach lunoamp directly.
- **iTerm2**: Cmd + ← → switch iTerm tabs by default. To use them in lunoamp,
  go to Settings > Profiles > Keys > Key Mappings, add Cmd+← (and →, ↑, ↓)
  with the action "Send Escape Sequence" and the text `[1;3D`
  (`[1;3C`, `[1;3A`, `[1;3B`). Option + arrows work without any setup if
  "Left Option key" is set to Esc+.
- **Terminal (built in)**: Cmd + arrows can't be passed through. Use Option +
  ← → (Option + ↑ ↓ need "Use Option as Meta key" in Settings > Profiles >
  Keyboard), or Tab and 1–4.

### Permissions

The first time you play or pause, macOS asks whether your terminal may control
Music. If you said no, turn it on under System Settings > Privacy & Security >
Automation.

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
- AppleScript (`NSAppleScript`) to control the Music app: play, pause, skip,
  play a song in a playlist, and read what's playing once a second.
- Raw terminal mode with ANSI escape codes for the full screen view; no
  extra dependency.
- Apple's `iTunesLibrary` framework (`ITLibrary`) to read the Music app's
  library. It is read only and works from a plain command line binary, unlike
  MusicKit, which needs a signed app.
- `Sources/LunoampCLI/Info.plist` is linked into the binary. macOS needs its
  `NSAppleMusicUsageDescription` before it will hand over the library, and
  `NSAppleEventsUsageDescription` explains the Music control prompt.

## Plan

1. **Library report.** Done.
2. **Full screen player.** Done: tabs, playlists, songs, player bar.
3. **Search.** Type to filter songs, albums, artists and playlists.
4. **Playlists.** Create, edit and export playlists.
5. **Themes.** Colour themes for the terminal output.

There is no EQ in the plan: Apple Music tracks are DRM protected, so no third
party app can change how they sound.
