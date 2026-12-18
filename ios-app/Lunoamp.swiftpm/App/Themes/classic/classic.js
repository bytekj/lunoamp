/*
 * lunoamp "Classic" theme: connects the page to the app through the
 * lunoamp bridge. Everything the theme knows comes from lunoamp.on(...)
 * and everything it does goes through lunoamp.send(...); see themes/README.md.
 */
(function () {
  "use strict";

  var $ = function (id) { return document.getElementById(id); };
  var app = $("app");
  var luno = window.lunoamp;

  var ui = {
    stateIcon: $("state-icon"),
    clock: $("clock"),
    spectrum: $("spectrum"),
    marquee: $("marquee"),
    marqueeText: $("marquee-text"),
    subline: $("subline"),
    lampPos: $("lamp-pos"),
    lampSrc: $("lamp-src"),
    lampStereo: $("lamp-stereo"),
    seek: $("seek"),
    prev: $("btn-prev"),
    play: $("btn-play"),
    pause: $("btn-pause"),
    stop: $("btn-stop"),
    next: $("btn-next"),
    lists: $("btn-lists"),
    lists2: $("btn-lists-2"),
    radio: $("btn-radio"),
    plToggle: $("btn-pl"),
    themes: $("btn-themes"),
    plTitle: $("pl-title"),
    search: $("search"),
    plList: $("pl-list"),
    plEmpty: $("pl-empty"),
    plCount: $("pl-count"),
    plTime: $("pl-time"),
    sheet: $("sheet"),
    sheetList: $("sheet-list"),
    sheetClose: $("btn-sheet-close"),
    toast: $("toast"),
  };

  var store = {
    get: function (k, d) { try { var v = localStorage.getItem("lunoamp.classic." + k); return v === null ? d : v; } catch (e) { return d; } },
    set: function (k, v) { try { localStorage.setItem("lunoamp.classic." + k, v); } catch (e) { /* not allowed here */ } },
  };

  var state = null;          // last state from the app
  var userStopped = false;   // Stop pressed: show stopped until playing again
  var showRemaining = store.get("remaining", "0") === "1";
  var seeking = false;
  var lastError = null;

  /* ---------- Formatting ---------- */

  function pad2(n) { return (n < 10 ? "0" : "") + n; }

  function mmss(seconds) {
    seconds = Math.max(0, Math.floor(seconds || 0));
    return Math.floor(seconds / 60) + ":" + pad2(seconds % 60);
  }

  function longTime(seconds) {
    seconds = Math.max(0, Math.floor(seconds || 0));
    var h = Math.floor(seconds / 3600);
    if (!h) return mmss(seconds);
    return h + ":" + pad2(Math.floor(seconds % 3600 / 60)) + ":" + pad2(seconds % 60);
  }

  function track() { return state && state.track ? state.track : null; }
  function status() {
    if (!track()) return "stopped";
    if (userStopped) return "stopped";
    return state.status;
  }

  /* ---------- LED clock: seven-segment digits drawn in SVG ---------- */

  var SVG = "http://www.w3.org/2000/svg";
  var SEGMENTS = {
    a: "1.3,0 8.7,0 7.3,2 2.7,2",
    b: "10,1.3 10,8.7 8,7.3 8,2.7",
    c: "10,9.3 10,16.7 8,15.3 8,10.7",
    d: "2.7,16 7.3,16 8.7,18 1.3,18",
    e: "0,9.3 2,10.7 2,15.3 0,16.7",
    f: "0,1.3 2,2.7 2,7.3 0,8.7",
    g: "1.3,9 2.7,8 7.3,8 8.7,9 7.3,10 2.7,10",
  };
  var DIGITS = {
    "0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc",
    "5": "afgcd", "6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abcdfg",
    "-": "g", " ": "",
  };
  var clockDigits = [];
  var clockShown = null;

  function buildClock() {
    ui.clock.setAttribute("viewBox", "-1 0 64 18");
    [{ x: 0, scale: 0.6 }, { x: 8, scale: 1 }, { x: 21, scale: 1 }, { x: 38, scale: 1 }, { x: 51, scale: 1 }]
      .forEach(function (slot) {
        var g = document.createElementNS(SVG, "g");
        g.setAttribute("transform", "translate(" + slot.x + " 0) skewX(-6) scale(" + slot.scale + " 1)");
        var segs = {};
        Object.keys(SEGMENTS).forEach(function (name) {
          var p = document.createElementNS(SVG, "polygon");
          p.setAttribute("points", SEGMENTS[name]);
          p.setAttribute("class", "off");
          g.appendChild(p);
          segs[name] = p;
        });
        ui.clock.appendChild(g);
        clockDigits.push(segs);
      });
    [5.5, 12.5].forEach(function (y) {
      var dot = document.createElementNS(SVG, "rect");
      dot.setAttribute("x", "33");
      dot.setAttribute("y", String(y - 1));
      dot.setAttribute("width", "2");
      dot.setAttribute("height", "2");
      dot.setAttribute("class", "on");
      ui.clock.appendChild(dot);
    });
  }

  // text is five characters: sign, minutes, minutes, seconds, seconds.
  function setClock(text) {
    if (text === clockShown) return;
    clockShown = text;
    for (var i = 0; i < clockDigits.length; i++) {
      var lit = DIGITS[text.charAt(i)] || "";
      var segs = clockDigits[i];
      for (var name in segs) segs[name].setAttribute("class", lit.indexOf(name) !== -1 ? "on" : "off");
    }
    ui.clock.setAttribute("aria-label", text.trim());
  }

  function clockText(seconds, negative) {
    var total = Math.max(0, Math.floor(seconds));
    return (negative ? "-" : " ") + pad2(Math.min(99, Math.floor(total / 60))) + pad2(total % 60);
  }

  function updateClock() {
    var t = track();
    if (!t) { setClock(" ----"); return; }
    var st = status();
    if (st === "stopped" || st === "notRunning") { setClock(" 0000"); return; }
    var pos = luno.position();
    setClock(showRemaining ? clockText((t.duration || 0) - pos, true) : clockText(pos, false));
  }

  ui.clock.addEventListener("click", function () {
    showRemaining = !showRemaining;
    store.set("remaining", showRemaining ? "1" : "0");
    updateClock();
  });

  /* ---------- Spectrum ---------- */

  // iPhone music can't be analysed by an app (Apple Music audio is
  // protected), so the bars are made up from the play position: a beat at a
  // steady tempo per song, heavier in the low bands, with random movement.
  var BANDS = 19;
  var bars = new Array(BANDS).fill(0);
  var peaks = new Array(BANDS).fill(0);
  var peakHold = new Array(BANDS).fill(0);
  var ctx = ui.spectrum.getContext("2d");
  var size = { w: 0, h: 0, dpr: 1 };

  function sizeSpectrum() {
    var rect = ui.spectrum.getBoundingClientRect();
    var dpr = window.devicePixelRatio || 1;
    size = { w: Math.round(rect.width * dpr), h: Math.round(rect.height * dpr), dpr: dpr };
    ui.spectrum.width = size.w;
    ui.spectrum.height = size.h;
  }

  function target(i, now, pulse, playing) {
    if (!playing) return 0;
    var tilt = 1 - i / BANDS * 0.55;
    var wave = 0.5 + 0.5 * Math.sin(now / 1000 * (1.3 + i * 0.41) + i * 1.7);
    var v = tilt * (0.25 + 0.45 * (i < 5 ? pulse : wave * 0.8)) + (Math.random() - 0.5) * 0.2;
    return Math.max(0, Math.min(1, v));
  }

  function drawSpectrum(now, dt) {
    var w = size.w, h = size.h, dpr = size.dpr;
    if (!w || !h) return;
    var playing = status() === "playing";
    var id = playing ? track().id : "";
    var seed = 0;
    for (var k = 0; k < id.length; k++) seed = (seed * 31 + id.charCodeAt(k)) & 0xffff;
    var beat = luno.position() * (90 + (seed % 50)) / 60;
    var pulse = Math.exp(-(beat - Math.floor(beat)) * 5);

    ctx.clearRect(0, 0, w, h);
    var gap = Math.max(1, Math.round(dpr));
    var barW = Math.max(1, Math.floor((w - gap * (BANDS - 1)) / BANDS));
    var cellH = Math.max(2, Math.round(2 * dpr));
    var cells = Math.floor((h + gap) / (cellH + gap));

    for (var i = 0; i < BANDS; i++) {
      var t = target(i, now, pulse, playing);
      // Fast rise, slower fall, and a peak that waits then drops.
      bars[i] += (t - bars[i]) * Math.min(1, dt * (t > bars[i] ? 30 : 7));
      if (bars[i] >= peaks[i]) { peaks[i] = bars[i]; peakHold[i] = 0; }
      else { peakHold[i] += dt; if (peakHold[i] > 0.5) peaks[i] = Math.max(bars[i], peaks[i] - dt * 0.6); }

      var x = i * (barW + gap);
      var lit = Math.round(bars[i] * cells);
      var peakCell = Math.round(peaks[i] * cells) - 1;
      for (var c = 0; c < cells; c++) {
        var frac = c / cells;
        if (c < lit) ctx.fillStyle = frac > 0.85 ? "#ff5a3c" : frac > 0.6 ? "#e9f25c" : "#3dff8b";
        else if (c === peakCell && peakCell > 0) ctx.fillStyle = "#c9cfdd";
        else ctx.fillStyle = "#0b1a11";
        ctx.fillRect(x, h - (c + 1) * (cellH + gap) + gap, barW, cellH);
      }
    }
  }

  /* ---------- Title marquee ---------- */

  var marqueeShown = null;

  function setMarquee(text) {
    if (text === marqueeShown) return;
    marqueeShown = text;
    ui.marquee.classList.remove("scrolling");
    ui.marqueeText.textContent = text;
    // Scroll only when it doesn't fit: show it twice and slide by one copy.
    requestAnimationFrame(function () {
      if (ui.marqueeText.scrollWidth <= ui.marquee.clientWidth) return;
      var spacer = "   \u2022\u2022\u2022   ";
      ui.marqueeText.textContent = text + spacer + text + spacer;
      var half = ui.marqueeText.scrollWidth / 2;
      ui.marqueeText.style.setProperty("--marquee-shift", -half + "px");
      ui.marquee.style.setProperty("--marquee-time", Math.max(6, half / 28) + "s");
      ui.marquee.classList.add("scrolling");
    });
  }

  function updateTitle() {
    var t = track();
    if (!t) {
      setMarquee(state && state.status === "notRunning" ? "lunoamp is waiting for the player" : "lunoamp \u2013 pick a song to play");
      ui.subline.textContent = "\u00a0";
      return;
    }
    var q = state.queue;
    var n = q && q.songIDs[q.index] === t.id ? (q.index + 1) + ". " : "";
    setMarquee(n + (t.artist ? t.artist + " \u2013 " : "") + t.title + " (" + mmss(t.duration) + ")");
    var song = luno.song(t.id);
    var bits = [t.album, song && song.year ? String(song.year) : ""].filter(Boolean);
    ui.subline.textContent = bits.join(" \u00b7 ") || "\u00a0";
  }

  /* ---------- The list in the playlist window ---------- */

  // What the playlist window shows: search results while the search box has
  // text, else the queue lunoamp is playing through, else all songs.
  var list = { key: "", ids: [], mode: "library" };
  var currentRow = null;

  function wantedList() {
    var text = ui.search.value.trim();
    if (text) {
      var r = luno.search;
      var fresh = r && r.text === text;
      return {
        mode: "search", text: text,
        ids: fresh ? r.songs.map(function (s) { return s.id; }) : (list.mode === "search" ? list.ids : []),
        matches: fresh ? r.songMatches : null, pending: !fresh,
      };
    }
    if (state && state.queue) return { mode: "queue", ids: state.queue.songIDs, title: state.queue.title };
    return { mode: "library", ids: luno.library.songs.map(function (s) { return s.id; }) };
  }

  function renderList() {
    var want = wantedList();
    var key = [want.mode, want.title || want.text || "", want.ids.length, want.ids[0], want.ids[want.ids.length - 1], luno.library.songs.length].join("|");
    var titles = { search: "Search: " + want.text, queue: want.title, library: "All songs" };
    ui.plTitle.textContent = titles[want.mode] || "Playlist";

    if (key !== list.key) {
      list = { key: key, ids: want.ids, mode: want.mode };
      var frag = document.createDocumentFragment();
      want.ids.forEach(function (id, i) {
        var song = luno.song(id);
        var li = document.createElement("li");
        li.dataset.index = String(i);
        li.dataset.id = id;
        var n = document.createElement("span");
        n.className = "n";
        n.textContent = (i + 1) + ".";
        var t = document.createElement("span");
        t.className = "t";
        t.textContent = song ? (song.artist ? song.artist + " \u2013 " : "") + song.title : "Unknown song";
        var d = document.createElement("span");
        d.className = "d";
        d.textContent = song ? mmss(song.durationMs / 1000) : "";
        li.appendChild(n); li.appendChild(t); li.appendChild(d);
        frag.appendChild(li);
      });
      ui.plList.textContent = "";
      ui.plList.appendChild(frag);
      ui.plList.scrollTop = 0;
      currentRow = null;
    }

    var empty = !want.ids.length;
    ui.plList.hidden = empty;
    ui.plEmpty.hidden = !empty;
    ui.plEmpty.textContent = want.mode === "search" ? (want.pending ? "Searching\u2026" : "Nothing found.") : "No songs here yet.";

    var count = want.ids.length === 1 ? "1 song" : want.ids.length + " songs";
    if (want.mode === "search" && want.pending) count = "\u2026";
    else if (want.mode === "search" && want.matches != null) {
      count = want.matches > want.ids.length ? want.ids.length + " of " + want.matches : want.matches + " found";
    }
    ui.plCount.textContent = count;
    ui.lampSrc.textContent = { search: "FIND", library: "LIB" }[want.mode] || queueLamp(state && state.queue);
    markCurrent(true);
    updatePosition();
    updateTimes();
  }

  function queueLamp(q) {
    if (!q) return "LIB";
    if (/^Playlist: /.test(q.title)) return "LIST";
    if (/^Search: /.test(q.title)) return "FIND";
    if (/^Radio /.test(q.title)) return "RADIO";
    return "LIB";
  }

  function markCurrent(scroll) {
    var t = track();
    var row = null;
    if (t) {
      var q = state.queue;
      if (list.mode === "queue" && q && q.songIDs[q.index] === t.id) row = ui.plList.children[q.index] || null;
      if (!row) row = ui.plList.querySelector('li[data-id="' + cssEscape(t.id) + '"]');
    }
    if (row === currentRow) return;
    if (currentRow) currentRow.classList.remove("current");
    currentRow = row;
    if (row) {
      row.classList.add("current");
      if (scroll) scrollIntoViewIfNeeded(row);
    }
  }

  function cssEscape(s) { return window.CSS && CSS.escape ? CSS.escape(s) : String(s).replace(/["\\]/g, "\\$&"); }

  function scrollIntoViewIfNeeded(row) {
    var box = ui.plList;
    var top = row.offsetTop - box.offsetTop;
    if (top < box.scrollTop || top + row.offsetHeight > box.scrollTop + box.clientHeight) {
      box.scrollTop = Math.max(0, top - box.clientHeight / 3);
    }
  }

  function updatePosition() {
    var q = state && state.queue;
    var t = track();
    var total = q ? q.songIDs.length : 0;
    var at = q && t && q.songIDs[q.index] === t.id ? q.index + 1 : 0;
    var width = Math.max(2, String(total).length);
    var pad = function (n) { var s = String(n); while (s.length < width) s = "0" + s; return s; };
    var dashes = new Array(width + 1).join("-");
    ui.lampPos.textContent = (at ? pad(at) : dashes) + "/" + (total ? pad(total) : dashes);
    ui.lampStereo.classList.toggle("on", status() === "playing");
  }

  // Time played in the list so far / length of the whole list.
  function updateTimes() {
    var total = 0, done = 0;
    var t = track();
    var q = state && state.queue;
    var counting = list.mode === "queue" && q && t && q.songIDs[q.index] === t.id;
    for (var i = 0; i < list.ids.length; i++) {
      var song = luno.song(list.ids[i]);
      var secs = song ? song.durationMs / 1000 : 0;
      total += secs;
      if (counting && i < q.index) done += secs;
    }
    if (counting && status() !== "stopped") done += luno.position();
    ui.plTime.textContent = longTime(done) + "/" + longTime(total);
  }

  // Plays from the list on screen, naming where the list came from.
  function playFromList(index) {
    var ids = list.ids;
    if (!ids[index]) return;
    userStopped = false;
    if (list.mode === "search") {
      luno.send("playSongs", { songIDs: ids, index: index, source: "search", query: ui.search.value.trim() });
    } else if (list.mode === "queue") {
      luno.send("playSongs", queueSource(state.queue, { songIDs: ids, index: index }));
    } else {
      luno.send("playSongs", { songIDs: ids, index: index, source: "songs" });
    }
  }

  // The queue's title says where it came from ("Playlist: Road trip",
  // "Search: queen", "Radio from ..."), so a tap keeps the same source.
  function queueSource(q, command) {
    var m;
    if ((m = /^Playlist: (.*)$/.exec(q.title))) {
      var same = luno.library.playlists.filter(function (p) { return p.name === m[1]; });
      var exact = same.filter(function (p) { return p.songIDs.join() === q.songIDs.join(); })[0] || same[0];
      if (exact) { command.source = "playlist"; command.playlistID = exact.id; return command; }
    } else if ((m = /^Search: (.*)$/.exec(q.title))) {
      command.source = "search"; command.query = m[1]; return command;
    } else if (/^Radio /.test(q.title)) {
      command.source = "radio"; return command;
    }
    command.source = "songs";
    return command;
  }

  ui.plList.addEventListener("click", function (e) {
    var li = e.target.closest("li");
    if (li) playFromList(Number(li.dataset.index));
  });

  var searchTimer = null;
  ui.search.addEventListener("input", function () {
    clearTimeout(searchTimer);
    var text = ui.search.value.trim();
    renderList();
    if (text) searchTimer = setTimeout(function () { luno.send("search", { text: text }); }, 250);
  });
  ui.search.addEventListener("keydown", function (e) {
    if (e.key === "Enter") {
      clearTimeout(searchTimer);
      if (ui.search.value.trim()) luno.send("search", { text: ui.search.value.trim() });
      ui.search.blur();
    }
  });

  /* ---------- Playlists sheet ---------- */

  function openSheet() {
    ui.sheetList.textContent = "";
    var all = luno.library.songs.map(function (s) { return s.id; });
    var items = [{ name: "All songs", songIDs: all, source: "songs" }].concat(
      luno.library.playlists
        .filter(function (p) { return p.kind !== "folder" && p.songIDs.length; })
        .map(function (p) { return { name: p.name, songIDs: p.songIDs, source: "playlist", id: p.id }; })
    );
    items.forEach(function (item) {
      var li = document.createElement("li");
      var t = document.createElement("span");
      t.className = "t";
      t.textContent = item.name;
      var d = document.createElement("span");
      d.className = "d";
      d.textContent = String(item.songIDs.length);
      li.appendChild(t); li.appendChild(d);
      li.addEventListener("click", function () {
        closeSheet();
        if (!item.songIDs.length) return;
        ui.search.value = "";
        userStopped = false;
        luno.send("playSongs", { songIDs: item.songIDs, index: 0, source: item.source, playlistID: item.id });
      });
      ui.sheetList.appendChild(li);
    });
    ui.sheet.hidden = false;
  }

  function closeSheet() { ui.sheet.hidden = true; }

  ui.lists.addEventListener("click", openSheet);
  ui.lists2.addEventListener("click", openSheet);
  ui.sheetClose.addEventListener("click", closeSheet);
  ui.sheet.addEventListener("click", function (e) { if (e.target === ui.sheet) closeSheet(); });

  /* ---------- Buttons ---------- */

  ui.prev.addEventListener("click", function () { userStopped = false; luno.send("previous"); });
  ui.next.addEventListener("click", function () { userStopped = false; luno.send("next"); });

  // Like the old desktop players: Play starts a stopped or paused song and
  // starts the song again when it is already playing.
  ui.play.addEventListener("click", function () {
    if (!track()) { playFromList(0); return; }
    var st = status();
    userStopped = false;
    if (st === "playing") luno.send("restart");
    else luno.send("play");
  });

  ui.pause.addEventListener("click", function () {
    if (!track() || userStopped) return;
    luno.send("playPause");
  });

  // The app has no stop, so Stop pauses and goes back to the start.
  ui.stop.addEventListener("click", function () {
    if (!track()) return;
    userStopped = true;
    luno.send("pause");
    luno.send("seek", { seconds: 0 });
    refresh();
  });

  ui.radio.addEventListener("click", function () {
    var t = track();
    if (!t) return;
    userStopped = false;
    ui.search.value = "";
    luno.send("startRadio", { songID: t.id });
  });

  ui.plToggle.addEventListener("click", function () {
    var hide = !app.classList.contains("no-playlist");
    app.classList.toggle("no-playlist", hide);
    ui.plToggle.setAttribute("aria-pressed", String(!hide));
    store.set("playlist", hide ? "0" : "1");
  });
  if (store.get("playlist", "1") === "0") {
    app.classList.add("no-playlist");
    ui.plToggle.setAttribute("aria-pressed", "false");
  }

  // Asks the app to show its list of themes. The app handles this itself;
  // it isn't a player command.
  ui.themes.addEventListener("click", function () { luno.send("showThemes"); });

  /* ---------- Seek bar ---------- */

  function setPct(input) {
    input.style.setProperty("--pct", (Number(input.value) / (Number(input.max) || 1) * 100) + "%");
  }

  function updateSeek() {
    if (seeking) return;
    var t = track();
    var dur = t && t.duration;
    ui.seek.value = dur && status() !== "stopped" ? Math.round(luno.position() / dur * 1000) : 0;
    setPct(ui.seek);
  }

  ui.seek.addEventListener("input", function () {
    seeking = true;
    setPct(ui.seek);
    var t = track();
    if (t && t.duration) setClock(clockText(Number(ui.seek.value) / 1000 * t.duration, false));
  });
  ui.seek.addEventListener("change", function () {
    seeking = false;
    var t = track();
    if (t && t.duration) luno.send("seek", { seconds: Number(ui.seek.value) / 1000 * t.duration });
  });

  /* ---------- Messages ---------- */

  var toastTimer = null;
  function toast(text) {
    if (!text) return;
    ui.toast.textContent = text;
    ui.toast.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { ui.toast.hidden = true; }, 3500);
  }

  /* ---------- Putting it together ---------- */

  function refresh() {
    var st = status();
    ui.stateIcon.setAttribute("data-status", st);
    ui.play.classList.toggle("down", st === "playing");
    ui.pause.classList.toggle("down", st === "paused");
    ui.radio.disabled = !track();
    updateTitle();
    updateClock();
    updateSeek();
    renderList();
  }

  luno.on("state", function (s) {
    var before = track() && track().id;
    state = s;
    if (s.status === "playing" || (s.track && s.track.id) !== before) userStopped = false;
    if (s.error && s.error !== lastError) toast(s.error);
    lastError = s.error || null;
    refresh();
  });
  luno.on("library", function () { list.key = ""; refresh(); });
  luno.on("search", function () { if (ui.search.value.trim()) renderList(); });
  luno.on("notice", toast);

  buildClock();
  setClock(" ----");
  sizeSpectrum();
  refresh();
  window.addEventListener("resize", function () { sizeSpectrum(); marqueeShown = null; updateTitle(); });

  var last = performance.now();
  var lastSecond = -1;
  function frame(now) {
    var dt = Math.min(0.1, (now - last) / 1000);
    last = now;
    drawSpectrum(now, dt);
    var sec = Math.floor(luno.position());
    if (sec !== lastSecond) {
      lastSecond = sec;
      if (!seeking) updateClock();
      updateTimes();
    }
    updateSeek();
    requestAnimationFrame(frame);
  }
  requestAnimationFrame(frame);

  luno.ready();
})();
