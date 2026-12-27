# lunoamp for iPhone

The iPhone app, built on [LunoampKit](../LunoampKit/). It lists your Music
library's songs and playlists, searches them, and plays them through the
iPhone's Music player, so songs keep playing when you leave the app and
Control Centre, the Lock Screen and headphones work as usual.

This is the first version: plain native screens. The UI will be themeable
with HTML and CSS themes; the app and themes talk through
`LunoampKit/Sources/LunoampKit/ThemeBridge.swift`.

| Folder | What it is |
| --- | --- |
| `Lunoamp.swiftpm/` | The app, as an Xcode app package. Open it in Xcode |
| `Lunoamp.swiftpm/App/PlayerModel.swift` | Library, queue, playback state and search; what the screens and themes use |
| `Lunoamp.swiftpm/App/Backend/` | Where music comes from: the iPhone's Music library (Apple's MediaPlayer framework), or demo songs |
| `Lunoamp.swiftpm/App/Views/` | The native screens: songs, playlists, search, mini player, full player |

## What you need

- A Mac with **Xcode 15 or later** (free from the Mac App Store).
- For your own iPhone: iOS 16 or later, a USB cable the first time, and an
  Apple ID. A **free** Apple ID is enough: the app reads your library with
  Apple's MediaPlayer framework, which needs only your permission on the
  phone. A paid Apple Developer account is not needed for this version.

## Run it in the simulator

1. In Finder, open the repo folder, then `ios-app`, and double-click
   `Lunoamp.swiftpm` (or in Xcode: File > Open and pick that folder).
2. Wait for Xcode to finish "Resolving packages" at the top of the window.
3. In the bar at the top, pick an iPhone simulator, e.g. "iPhone 15".
4. Press Run (the ▶ button, or Cmd+R).

The simulator has no Music library, so the app shows made-up demo songs and
plays no sound. Everything else works: lists, search, the player screen,
skipping and seeking.

## Run it on your iPhone

1. Connect the iPhone to the Mac with a cable and unlock it. Tap **Trust**
   if it asks.
2. On the iPhone, turn on **Developer Mode**: Settings > Privacy & Security >
   Developer Mode, then restart when asked. (The switch appears after the
   iPhone has been connected to Xcode once.)
3. In Xcode, click **Lunoamp** at the top of the left sidebar, then the
   **Signing & Capabilities** tab. Under Team, pick your name
   ("Personal Team") or add your Apple ID with **Add an Account…**.
   If Xcode says the bundle identifier is taken, change
   `io.github.bytekj.lunoamp` to something of your own, e.g.
   `com.yourname.lunoamp`.
4. Pick your iPhone in the bar at the top and press Run.
5. The first time, the iPhone refuses to open the app. On the iPhone go to
   Settings > General > VPN & Device Management, tap your Apple ID under
   Developer App and tap **Trust**. Then run again.
6. When lunoamp asks to read your Music library, tap **Allow**. If you said
   no, turn on Media & Apple Music for lunoamp in Settings.

With a free Apple ID, apps you install this way stop opening after 7 days;
press Run in Xcode again to renew it.

## How it plays music

- **Library**: `MPMediaQuery` reads every song and playlist in the Music
  library, including Apple Music songs you added to your library. It doesn't
  see Apple Music's catalogue (songs you haven't added).
- **Playback**: `MPMusicPlayerController.systemMusicPlayer`, the same player
  the Music app uses. lunoamp hands it the whole queue (a playlist, all
  songs, search results or a radio), so its own next and previous stay in
  that queue.
- **IDs**: songs and playlists use the same 16 hex digit persistent IDs as
  the Mac player.
- **Not yet**: editing playlists. MediaPlayer can only create playlists and
  add songs to them; renaming, deleting and removing songs need MusicKit,
  which needs a paid Apple Developer account.

## For themes

`PlayerModel` is all a theme needs:

- `messages` publishes every `ThemeMessage` (state, library, search
  results) as it happens, and `messagesForNewTheme()` gives the first ones.
- `perform(_ command: ThemeCommand)` does what the theme asks.

`RootView` in `App/LunoampApp.swift` is where a theme's web view goes, with
`NativePlayerView` as the fallback.
