/*
 * lunoamp theme bridge (bridge version 1).
 *
 * Every theme loads this file. It gives the theme one object,
 * `window.lunoamp`, for reading what is playing and sending commands, both
 * inside the iPhone app (a WKWebView) and in a desktop browser.
 *
 * The messages are the ones in LunoampKit/Sources/LunoampKit/ThemeBridge.swift:
 * the app calls `lunoamp.receive({kind, version, data})` with kind "state",
 * "library", "search" or "notice", and the theme posts commands such as
 * `{type: "next"}` to the app's "lunoamp" message handler.
 *
 *   lunoamp.on("state", fn)     fn(state)   status, track, position, queue, error
 *   lunoamp.on("library", fn)   fn(library) songs and playlists
 *   lunoamp.on("search", fn)    fn(results) answer to send("search", {text})
 *   lunoamp.on("notice", fn)    fn(text)    something to show the user
 *   lunoamp.send("seek", { seconds: 42 })   any command from ThemeBridge.swift
 *   lunoamp.song(id)            a song from the library, or null
 *   lunoamp.position()          seconds into the song now
 *   lunoamp.ready()             call once handlers are set up
 *
 * Outside the app this file loads mock-host.js from its own folder: a
 * pretend app with made-up songs, so a theme previews by opening its
 * index.html in a browser.
 */
(function () {
  "use strict";
  if (window.lunoamp) return; // loaded twice

  var BRIDGE_VERSION = 1;
  var listeners = {};
  var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.lunoamp;
  var waiting = []; // commands sent before the mock host has loaded
  var songsByID = {};
  var warnedVersion = false;

  var api = {
    bridgeVersion: BRIDGE_VERSION,
    /** True inside the app, false in a browser preview. */
    inApp: !!handler,
    state: null,
    library: { songs: [], playlists: [] },
    search: null,

    on: function (kind, fn) {
      (listeners[kind] = listeners[kind] || []).push(fn);
      // Late listeners get what is already known.
      if (kind === "state" && api.state) safeCall(fn, api.state);
      if (kind === "library" && api.library.songs.length) safeCall(fn, api.library);
      return api;
    },

    off: function (kind, fn) {
      listeners[kind] = (listeners[kind] || []).filter(function (f) { return f !== fn; });
      return api;
    },

    /** Sends a command, e.g. send("playSongs", { songIDs: [...], index: 2 }). */
    send: function (type, fields) {
      var command = { type: type };
      if (fields) for (var key in fields) {
        if (Object.prototype.hasOwnProperty.call(fields, key) && fields[key] !== undefined) command[key] = fields[key];
      }
      post(command);
    },

    song: function (id) { return songsByID[id] || null; },

    /** Seconds into the current song now, moving on while playing. */
    position: function () {
      var s = api.state;
      if (!s || !s.track) return 0;
      var pos = s.position || 0;
      if (s.status === "playing" && s.positionAt) pos += Math.max(0, (Date.now() - s.positionAt) / 1000);
      return Math.min(s.track.duration || pos, pos);
    },

    /** Asks the app for everything a new theme needs. */
    ready: function () {
      post({ type: "requestLibrary" });
      post({ type: "requestState" });
    },

    /** Called by the app with one message: {kind, version, data}, or its JSON. */
    receive: function (message) {
      if (typeof message === "string") {
        try { message = JSON.parse(message); } catch (e) { return; }
      }
      if (!message || typeof message.kind !== "string") return;
      if (message.version > BRIDGE_VERSION && !warnedVersion && window.console) {
        warnedVersion = true;
        console.warn("lunoamp: the app speaks bridge version " + message.version + ", this theme knows " + BRIDGE_VERSION);
      }
      var data = message.data;
      switch (message.kind) {
        case "state":
          api.state = data;
          break;
        case "library":
          api.library = { songs: (data && data.songs) || [], playlists: (data && data.playlists) || [] };
          songsByID = {};
          api.library.songs.forEach(function (s) { songsByID[s.id] = s; });
          data = api.library;
          break;
        case "search":
          api.search = data;
          break;
      }
      emit(message.kind, data);
    },
  };

  function safeCall(fn, value) {
    try { fn(value); } catch (e) { if (window.console) console.error("lunoamp theme:", e); }
  }

  function emit(kind, value) {
    (listeners[kind] || []).slice().forEach(function (fn) { safeCall(fn, value); });
  }

  function post(command) {
    if (handler) handler.postMessage(command);
    else if (window.__lunoampMockHost) window.__lunoampMockHost.post(command);
    else waiting.push(command);
  }

  // Not in the app: load the pretend app that sits next to this file.
  if (!handler) {
    var me = document.currentScript && document.currentScript.src;
    var script = document.createElement("script");
    script.src = me ? me.replace(/lunoamp-bridge\.js(\?.*)?$/, "mock-host.js") : "../_shared/mock-host.js";
    script.onload = function () {
      var queued = waiting;
      waiting = [];
      queued.forEach(post);
    };
    (document.head || document.documentElement).appendChild(script);
  }

  window.lunoamp = api;
})();
