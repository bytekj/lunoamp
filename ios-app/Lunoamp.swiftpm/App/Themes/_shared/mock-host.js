/*
 * A pretend lunoamp app for previewing themes in a desktop browser.
 *
 * lunoamp-bridge.js loads this file only when the page isn't inside the app.
 * It "plays" made-up songs on a timer and answers the commands of
 * LunoampKit's ThemeBridge the way the iPhone app's PlayerModel does, so a
 * theme can be tried by opening its index.html.
 *
 * Add these to the theme page's address to try other situations:
 *   ?status=paused   start paused
 *   ?songs=0         an empty library
 *   ?songs=2000      a big library, to check long lists stay quick
 *   ?queue=none      nothing chosen yet (no queue, no song)
 */
(function () {
  "use strict";

  var params = new URLSearchParams(window.location.search);

  // Made-up songs, so nothing here belongs to anyone.
  var rows = [
    ["Neon Harbour", "The Static Coast", "Night Signals", "Synthpop", 1998, 214],
    ["Paper Satellites", "Mira Vale", "Low Orbit", "Indie", 2003, 187],
    ["Monsoon Engine", "Dhruv & The Delay", "Wet Roads", "Electronic", 2011, 262],
    ["Cassette Summer", "The Static Coast", "Night Signals", "Synthpop", 1998, 241],
    ["Glass Lighthouse", "Orla Finch", "Saltwater Hymns", "Folk", 2016, 199],
    ["Overdrive Lullaby", "Kilowatt Choir", "Amp Hum", "Rock", 1997, 318],
    ["Marine Drive at 2 AM", "Dhruv & The Delay", "Wet Roads", "Electronic", 2011, 276],
    ["Velvet Modem", "56k Dreams", "Handshake", "Chiptune", 1999, 152],
    ["Small Hours", "Mira Vale", "Low Orbit", "Indie", 2003, 223],
    ["Copper Tides", "Orla Finch", "Saltwater Hymns", "Folk", 2016, 247],
    ["Pixel Rain", "56k Dreams", "Handshake", "Chiptune", 1999, 133],
    ["Long Wave Goodbye", "Kilowatt Choir", "Amp Hum", "Rock", 1997, 291],
    ["A Very Long Song Title That Has To Scroll Across The Little Display", "The Static Coast", "B-Sides", "Synthpop", 0, 365],
    ["Tape Hiss Sunrise", "Ana Ribeiro Quartet", "Morning Takes", "Jazz", 2008, 402],
  ];
  var wanted = params.has("songs") ? Math.max(0, parseInt(params.get("songs"), 10) || 0) : rows.length;
  var songs = [];
  for (var i = 0; i < wanted; i++) {
    var r = rows[i % rows.length];
    var lap = Math.floor(i / rows.length);
    var song = {
      id: ("0000000000000000" + (0xA000 + i).toString(16).toUpperCase()).slice(-16),
      title: lap ? r[0] + " (take " + (lap + 1) + ")" : r[0],
      artist: r[1], album: r[2], genre: r[3],
      durationMs: (r[5] + (lap * 7) % 40) * 1000,
    };
    if (r[4]) song.year = r[4]; // missing when unknown, like ThemeSong
    songs.push(song);
  }
  var byID = {};
  songs.forEach(function (s) { byID[s.id] = s; });
  function ids(list) {
    return list.filter(function (n) { return n < songs.length; }).map(function (n) { return songs[n].id; });
  }

  var playlists = [
    { id: "00000000000000B1", name: "Late night drive", kind: "playlist", songIDs: ids([0, 2, 6, 3, 12]) },
    { id: "00000000000000B2", name: "Acoustic", kind: "playlist", songIDs: ids([4, 9, 1, 8]) },
    { id: "00000000000000B3", name: "Recently added", kind: "smart", songIDs: ids([13, 10, 7]) },
    { id: "00000000000000B4", name: "Mixes", kind: "folder", songIDs: [] },
  ];
  var playlistByID = {};
  playlists.forEach(function (p) { playlistByID[p.id] = p; });

  // lunoamp's queue, like LunoampKit's PlayQueue.
  var queue = null;
  var player = { status: "stopped", position: 0, startedAt: 0, songID: null };
  var searchText = "";

  if (songs.length && params.get("queue") !== "none") {
    queue = { title: "All songs", songIDs: songs.map(function (s) { return s.id; }), index: 0 };
    player.songID = queue.songIDs[0];
    player.status = params.get("status") === "paused" ? "paused" : "playing";
    player.startedAt = Date.now();
  }

  function position() {
    return player.status === "playing" ? player.position + (Date.now() - player.startedAt) / 1000 : player.position;
  }
  function freeze() { player.position = position(); player.startedAt = Date.now(); }

  function deliver(kind, data) {
    var message = JSON.stringify({ kind: kind, version: 1, data: data });
    setTimeout(function () { window.lunoamp.receive(message); }, 0); // asynchronous, like the app
  }

  function sendState() {
    var song = byID[player.songID];
    var state = {
      status: song ? player.status : "stopped",
      position: song ? position() : 0,
      positionAt: Date.now(),
    };
    // Missing rather than null when there is none, like Swift's encoder.
    if (song) state.track = { id: song.id, title: song.title, artist: song.artist, album: song.album, duration: song.durationMs / 1000 };
    if (queue) state.queue = { title: queue.title, songIDs: queue.songIDs.slice(), index: queue.index };
    deliver("state", state);
  }

  function sendLibrary() { deliver("library", { songs: songs, playlists: playlists }); }

  function runSearch() {
    var words = searchText.toLowerCase().split(/\s+/).filter(Boolean);
    var hits = words.length ? songs.filter(function (s) {
      var hay = (s.title + " " + s.artist + " " + s.album + " " + s.genre).toLowerCase();
      return words.every(function (w) { return hay.indexOf(w) !== -1; });
    }) : [];
    deliver("search", {
      text: searchText, songs: hits.slice(0, 200), songMatches: hits.length,
      artists: [], albums: [], playlistIDs: [],
    });
  }

  function playAt(index) {
    queue.index = index;
    player.songID = queue.songIDs[index];
    player.position = 0;
    player.startedAt = Date.now();
    player.status = "playing";
  }

  // The phone's player moves through the queue it was given and stops at the end.
  function skip(direction) {
    if (!queue) return;
    var next = queue.index + direction;
    if (next >= queue.songIDs.length) {
      queue.index = queue.songIDs.length - 1;
      player.status = "stopped";
      player.position = 0;
      return;
    }
    playAt(Math.max(0, next));
  }

  function handle(command) {
    var song = byID[player.songID];
    switch (command.type) {
      case "playPause":
        if (!song) break;
        freeze();
        player.status = player.status === "playing" ? "paused" : "playing";
        break;
      case "play":
        if (song && player.status !== "playing") { freeze(); player.status = "playing"; }
        break;
      case "pause":
        if (song && player.status === "playing") { freeze(); player.status = "paused"; }
        break;
      case "next": skip(1); break;
      case "previous":
        if (song && position() > 3) { player.position = 0; player.startedAt = Date.now(); }
        else skip(-1);
        break;
      case "restart":
        if (song) { player.position = 0; player.startedAt = Date.now(); }
        break;
      case "seek":
        if (song) {
          player.position = Math.max(0, Math.min(song.durationMs / 1000, Number(command.seconds) || 0));
          player.startedAt = Date.now();
        }
        break;
      case "playSongs": {
        var list = (command.songIDs || []).filter(function (id) { return byID[id]; });
        if (!list.length) break;
        var source = command.source || "songs";
        var title = "All songs";
        if (source === "playlist") title = "Playlist: " + ((playlistByID[command.playlistID] || {}).name || "Playlist");
        else if (source === "search") title = "Search: " + (command.query || "");
        else if (source === "radio") title = "Radio from " + byID[list[0]].title;
        queue = { title: title, songIDs: list, index: 0 };
        playAt(Math.min(Math.max(0, command.index || 0), list.length - 1));
        break;
      }
      case "startRadio": {
        var seed = byID[command.songID || player.songID];
        if (!seed) break;
        var like = songs.filter(function (s) { return s.id !== seed.id && (s.artist === seed.artist || s.genre === seed.genre); });
        queue = { title: "Radio from " + seed.title, songIDs: [seed.id].concat(like.map(function (s) { return s.id; })), index: 0 };
        playAt(0);
        break;
      }
      case "search":
        searchText = String(command.text || "");
        runSearch();
        return;
      case "requestState": break;
      case "requestLibrary": sendLibrary(); return;
      case "showThemes":
        // Handled by the app, not the player: it opens the list of themes.
        deliver("notice", "In the app, this opens the list of themes.");
        return;
      default:
        // The app answers an unknown command with a notice too.
        deliver("notice", "The app doesn't know the theme command \"" + command.type + "\".");
        return;
    }
    sendState();
  }

  // Twice a second, like PlayerModel's timer: move on at the end of a song,
  // and resend the state about once a second while playing.
  var ticks = 0;
  setInterval(function () {
    var song = byID[player.songID];
    if (song && player.status === "playing" && position() >= song.durationMs / 1000) {
      skip(1);
      sendState();
    } else if (song && player.status === "playing" && ++ticks % 2 === 0) {
      sendState();
    }
  }, 500);

  window.__lunoampMockHost = { post: function (command) { handle(JSON.parse(JSON.stringify(command))); } };
})();
