# lunoamp themes

A theme is an HTML5 + CSS page that draws the whole player. The iPhone app
shows it full screen in a web view and talks to it with the ThemeBridge
messages from LunoampKit, so every theme can play, pause, skip, search and
pick playlists the same way. The plain native screens are always there as a
fallback, and as the "Plain" choice in the Themes list.

| Folder | What's in it |
| --- | --- |
| `_shared/lunoamp-bridge.js` | The script every theme loads first. It sets up `window.lunoamp`, which receives the app's messages and sends the theme's commands. |
| `_shared/mock-host.js` | A pretend app with invented songs, so a theme runs in a desktop browser. Loaded by the bridge only when there's no app around it. |
| `classic/` | The first theme: a compact dark player with an LED clock, a spectrum, small transport buttons and a playlist window, in the style of late-90s desktop players. All artwork is original CSS and SVG. |

Folders starting with `_` aren't themes.

## Preview a theme in a browser

Open `classic/index.html` in Safari, Chrome or Firefox (double-click it, no
server needed). Make the window narrow, or use the browser's phone view, to
see it at iPhone size. It plays 14 made-up songs: nothing makes sound, but
the clock, spectrum, playlist, search and playlists all work.

Add these to the address to try other cases:

| Option | Shows |
| --- | --- |
| `?status=paused` | Starts paused instead of playing. |
| `?queue=none` | Nothing chosen yet, as when the app has just started. |
| `?songs=0` | An empty library. |
| `?songs=2000` | A big library, to check scrolling and speed. |

Options combine, for example `index.html?songs=2000&status=paused`.

## Theme folder

```
mytheme/
  theme.json     required
  index.html     the page named by "entry"
  ...            any CSS, JS, SVG, fonts or images it uses
```

`theme.json`:

| Field | Meaning |
| --- | --- |
| `id` | Unique, lower case. Saved as the user's choice. |
| `name` | Shown in the Themes list. |
| `version` | The theme's own version, like `1.0.0`. |
| `author` | Optional. |
| `description` | One line, shown in the Themes list. |
| `bridgeVersion` | The ThemeBridge version the theme was written for. The app skips themes newer than it understands. |
| `entry` | The page to load, usually `index.html`. |
| `background` | `#rrggbb` shown behind the page while it loads and under the notch. |
| `statusBar` | `light` for white status bar text over a dark theme, `dark` for black text. |

A theme may load files from its own folder and from `_shared/`. It can't
reach the web: the app blocks any page outside the Themes folder, so keep
fonts and scripts in the folder.

The page fills the whole screen. Use
`<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">`
and the CSS `env(safe-area-inset-top)` and friends to keep clear of the
notch and the home bar.

## Talking to the app

Load the bridge first, then your own script:

```html
<script src="../_shared/lunoamp-bridge.js"></script>
<script src="mytheme.js"></script>
```

Then, in your script:

```js
const luno = window.lunoamp;

luno.on("state", (state) => { /* status, track, position, queue */ });
luno.on("library", (library) => { /* songs and playlists */ });
luno.on("search", (results) => { /* results for the last search */ });
luno.on("notice", (text) => { /* something to show the user */ });

luno.ready();                      // asks the app for the library and state

luno.send("playPause");
luno.send("playSongs", { songIDs: ["..."], index: 0, source: "playlist", playlistID: "..." });
luno.send("search", { text: "orla" });
```

Useful helpers: `luno.state`, `luno.library` (with `songsByID`),
`luno.search`, `luno.song(id)` and `luno.position()`, which counts the
seconds on from the last state message while a song plays, so a clock can
tick smoothly between messages.

The messages and commands themselves are described, and tested, in
[`LunoampKit/Sources/LunoampKit/ThemeBridge.swift`](../../../../LunoampKit/Sources/LunoampKit/ThemeBridge.swift).
In short, the app sends `{kind, version, data}` with kind `state`,
`library`, `search` or `notice`, and the theme sends `{type, ...}` with type
`playPause`, `play`, `pause`, `next`, `previous`, `restart`, `seek`,
`playSongs`, `startRadio`, `search`, `requestState` or `requestLibrary`.

One more command is handled by the app rather than the player:
`luno.send("showThemes")` opens the Themes list. Every theme should have a
button for it, or the user can't get back to the plain screens.

What a theme can't do yet, because the app can't do it with the Music
library: there's no real audio to analyse, so a spectrum has to be made up
from the play position (the Classic theme does this); and there's no volume,
shuffle or repeat. A Stop button can pause and go back to the start, as
Classic does.

## Add a theme to the app

1. Make a folder next to `classic/` with a `theme.json` and your page.
2. Preview it in a browser as above.
3. Build the app. Themes are copied into the app as they are, so it shows up
   in the Themes list straight away.

To debug a theme on the phone, build the app in Debug, then on the Mac open
Safari's Develop menu, pick the iPhone, and pick the theme's page.
