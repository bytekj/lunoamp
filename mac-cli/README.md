# lunoamp CLI (macOS)

A command line music player for macOS, written in Swift. It reads the library
of Apple's Music app and plays through the Music app, so Apple Music songs
work too.

## How to run it

### 1. What you need

- A Mac with **macOS 13 (Ventura) or later**, and the **Music app** with your
  library in it.
- **Swift**, which comes with Xcode 16 or later, or just Apple's free command
  line tools. Check with `swift --version`. If it isn't installed, run:

  ```sh
  xcode-select --install
  ```

- An internet connection for the first build only (it downloads Apple's
  swift-argument-parser package).

### 2. Get the code

Either clone it with git:

```sh
git clone https://github.com/bytekj/lunoamp.git
cd lunoamp/mac-cli
```

Or download it without git: on the GitHub page press **Code > Download ZIP**,
open the ZIP (it unpacks to a folder called `lunoamp-main`), then in Terminal:

```sh
cd ~/Downloads/lunoamp-main/mac-cli
```

Keep the `mac-cli` and `LunoampKit` folders side by side: the player builds
LunoampKit, the shared library, from `../LunoampKit`.

### 3. Build and run

From inside the `mac-cli` folder:

```sh
swift build -c release            # takes a minute the first time
.build/release/lunoamp            # opens the full screen player
.build/release/lunoamp library report
```

Always build from inside `mac-cli`: the build reads `Sources/LunoampCLI/Info.plist`
from there. While developing, `swift run lunoamp` builds and runs in one step.

### 4. Optional: run it from anywhere

Copy the binary into a folder on your PATH, then just type `lunoamp`:

```sh
sudo mkdir -p /usr/local/bin && sudo cp .build/release/lunoamp /usr/local/bin/
```

To remove it later: `sudo rm /usr/local/bin/lunoamp`.

### 5. Allow the permission prompts

macOS asks twice, both times naming your terminal app (Terminal, iTerm,
Ghostty, VS Code...):

- **Media & Apple Music**, when lunoamp first reads your library. Without it
  the library is empty or lunoamp stops with an error.
- **Automation (control Music)**, the first time you play, pause or skip.

If you pressed Don't Allow, turn them on under System Settings > Privacy &
Security > **Media & Apple Music** and > **Automation**, then run lunoamp
again. macOS may ask again after a rebuild, because the binary changed.

### 6. Keys

Space plays or pauses, Enter plays a song or opens a playlist, and q quits.
Tabs switch with Cmd/Option + ← →, or Tab. Option + R starts a radio. See the key table below
and the note on Cmd + arrow keys, which most terminals keep for themselves.

### 7. Updating

The player checks GitHub for a newer version when it starts (and every few
hours while it runs). The line between the player bar and the shortcuts shows
the result:

- `lunoamp 0.3.0 · up to date`, or
- `⬆ Update available: lunoamp 0.4.0 (you have 0.3.0). Press u for how to update.`

Press **u** to see the steps for your copy, or run `lunoamp update` in
Terminal. They are:

- **If you cloned with git:**

  ```sh
  cd lunoamp/mac-cli
  git pull
  swift build -c release
  ```

- **If you downloaded the ZIP:** download the new ZIP
  (<https://github.com/bytekj/lunoamp/archive/refs/heads/main.zip>), unzip it,
  then `cd ~/Downloads/lunoamp-main/mac-cli && swift build -c release`.

- **If you copied lunoamp to `/usr/local/bin`**, copy the new build there
  again: `sudo cp .build/release/lunoamp /usr/local/bin/`.

Then quit the player (q) and start it again.

The check only downloads the small `mac-cli/VERSION` file from GitHub and
sends nothing about you. Turn it off with `export LUNOAMP_NO_UPDATE_CHECK=1`.

For maintainers: when you change the player, bump the version in both
`mac-cli/VERSION` and `LunoampVersion.current` in
`Sources/LunoampCLI/UpdateChecker.swift`. Players compare their built-in
version with `VERSION` on the main branch.

### If something goes wrong

- `swift: command not found`: run `xcode-select --install`.
- `error: unable to fetch swift-argument-parser`: check your internet
  connection and build again.
- "Make the window bigger": the player needs at least 41 × 11 characters.
- The screen looks garbled after a crash: type `reset` and press Return.

## Full screen player

Run `lunoamp` with no arguments. Tabs along the top, the list in the middle,
and the player bar at the bottom:

- **Now Playing**: the playlist (or radio) you are playing from, with the
  current song marked ▶ and the next one marked », plus "Up next" at the top.
- **Playlists**: your playlists. Enter opens one, Enter on a song plays it.
- **Songs**: every song, by artist and album.
- **Library**: the library report.

The bottom line always shows the shortcuts for the screen you are on.

### Playing a playlist

When you play a song from a playlist, lunoamp remembers that playlist. Next
and previous (n / p, or ← → in the player bar) move through that playlist in
order, and when a song ends lunoamp starts the next one from the same list,
even if Music's shuffle or Autoplay would pick something else. Previous
restarts the song if it has been playing for more than 3 seconds, like Music.
The keyboard's media keys (⏮ ⏭ on Apple keyboards) and Music's own buttons
go straight to Music, which doesn't know lunoamp's list, so Music may jump to
a random song. lunoamp notices within about a second and plays the right
song from your playlist instead, so you may hear a moment of the other song.
If you start another of your playlists in the Music app itself, lunoamp lets
Music lead again.

### Radio (Option + R)

Option + R starts a radio from the song that is playing. **It is lunoamp's own
radio, built from your library**, not an Apple Music station: Music's
scripting can't start a station or read its Up Next list. lunoamp picks songs
by the same artist and in the same genre, close in year, mixes them so no
artist plays twice in a row, and adds more as you go. The current song keeps
playing; Now Playing shows the radio and what's up next.

In macOS Terminal, Option + R types ® by default, which lunoamp understands.

Above the player bar, two LED meters show the left and right channels, green
to yellow to red with a held peak. **They are simulated**: a command line tool
can't easily read the Music app's audio, so the LEDs follow the song's
position with a beat and random movement. They move while playing, settle on
pause and drop to zero when stopped.

The player bar is colour coded: green ▶ PLAYING, yellow ‖ PAUSED,
red ■ STOPPED, grey when Music isn't open.

| Keys | What they do |
| --- | --- |
| Cmd/Option + ← → | Previous / next tab (also Tab, Shift+Tab) |
| Cmd/Option + ↑ | Jump to Now Playing |
| Cmd/Option + ↓ | Focus the player bar: ← → previous/next song, ↑ or Esc back |
| ↑ ↓, Page Up/Down, g/G | Move in the list |
| Enter | Play song / open playlist |
| Esc or Backspace | Back out of a playlist |
| Space | Play / pause |
| n / p | Next / previous song in the playlist or radio |
| Option + R | Start a radio from the current song |
| u | Show how to update (when an update is available) |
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
  Keyboard), or Tab and Shift+Tab.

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

- [LunoampKit](../LunoampKit/), the shared library, for the song and playlist
  types, the play queue and the radio. `LibraryStore` and `MusicController`
  are the Mac's versions of its `SongLibrary` and `PlaybackController`.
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
2. **Full screen player.** Done: tabs, playlists, songs, player bar, playlist
   playback, radio from your library.
3. **Search.** Type to filter songs, albums, artists and playlists.
4. **Playlists.** Create, edit and export playlists.
5. **Themes.** Colour themes for the terminal output.

There is no EQ in the plan: Apple Music tracks are DRM protected, so no third
party app can change how they sound.
