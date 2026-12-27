import Foundation

/// The messages between an app and a UI theme written in HTML, CSS and
/// JavaScript (for example a theme shown in a web view on the iPhone).
///
/// The app sends the theme `ThemeMessage`s as JSON: the player's state, the
/// library and search results. The theme sends the app `ThemeCommand`s as
/// JSON: play, pause, skip, play these songs, search. Keeping both shapes
/// here means every theme talks to every app the same way, and the shapes
/// are tested without a phone.
///
/// In a web view the theme posts commands with
/// `window.webkit.messageHandlers.lunoamp.postMessage({type: "next"})`
/// and receives messages through `window.lunoamp.receive(message)`.
public enum ThemeBridge {
    /// Name of the script message handler the theme posts commands to.
    public static let handlerName = "lunoamp"
    /// Bumped when a message or command changes in a way old themes can't read.
    public static let version = 1
}

// MARK: - App to theme

/// The song that's playing, as a theme shows it.
public struct ThemeTrack: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var artist: String
    public var album: String
    /// Seconds.
    public var duration: Double

    public init(id: String, title: String, artist: String, album: String, duration: Double) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }
}

/// What the app is playing through: a playlist, all songs, search results or a radio.
public struct ThemeQueue: Codable, Equatable, Sendable {
    /// e.g. "Playlist: Road trip" or "All songs".
    public var title: String
    public var songIDs: [String]
    /// Position of the current song in `songIDs`, from 0.
    public var index: Int

    public init(title: String, songIDs: [String], index: Int) {
        self.title = title
        self.songIDs = songIDs
        self.index = index
    }

    public init(_ queue: PlayQueue) {
        self.init(title: queue.title, songIDs: queue.songIDs, index: queue.index)
    }
}

/// The player's state. The app sends it when anything changes, and about
/// once a second while playing, so a theme can move its progress bar
/// smoothly between messages from `position`, `positionAt` and `status`.
public struct ThemeState: Codable, Equatable, Sendable {
    /// "notRunning", "stopped", "playing", "paused" or "other".
    public var status: String
    public var track: ThemeTrack?
    /// Seconds into the song when the state was read.
    public var position: Double
    /// When `position` was read, in milliseconds since 1970, like `Date.now()` in JavaScript.
    public var positionAt: Double
    public var queue: ThemeQueue?
    /// Set when the last command failed, for a status line.
    public var error: String?

    public init(
        status: String, track: ThemeTrack?, position: Double, positionAt: Double,
        queue: ThemeQueue?, error: String? = nil
    ) {
        self.status = status
        self.track = track
        self.position = position
        self.positionAt = positionAt
        self.queue = queue
        self.error = error
    }

    public init(playback: PlaybackState, queue: PlayQueue?, error: String? = nil) {
        let track = playback.trackID.map {
            ThemeTrack(id: $0, title: playback.title, artist: playback.artist,
                       album: playback.album, duration: playback.duration)
        }
        self.init(
            status: Self.statusName(playback.status), track: track,
            position: playback.position,
            positionAt: (playback.readAt.timeIntervalSince1970 * 1000).rounded(),
            queue: queue.map(ThemeQueue.init), error: error
        )
    }

    public static func statusName(_ status: PlaybackState.Status) -> String {
        switch status {
        case .notRunning: return "notRunning"
        case .stopped: return "stopped"
        case .playing: return "playing"
        case .paused: return "paused"
        case .other: return "other"
        }
    }
}

/// One song in the library, as a theme lists it.
public struct ThemeSong: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var artist: String
    public var album: String
    public var genre: String
    /// Missing when the year isn't known.
    public var year: Int?
    public var durationMs: Int

    public init(_ song: LibrarySong) {
        id = song.id
        title = song.title
        artist = song.artist
        album = song.album
        genre = song.genre
        year = song.year > 0 ? song.year : nil
        durationMs = song.durationMs
    }
}

/// One playlist, as a theme lists it.
public struct ThemePlaylist: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    /// "playlist", "smart", "folder" or "genius".
    public var kind: String
    public var songIDs: [String]

    public init(_ playlist: LibraryPlaylist) {
        id = playlist.id
        name = playlist.name
        kind = playlist.kind
        songIDs = playlist.songIDs
    }
}

/// The whole library: sent once when the theme loads (or asks with
/// `requestLibrary`) and again when the library changes.
public struct ThemeLibrary: Codable, Equatable, Sendable {
    /// Music only, in the order the app lists them.
    public var songs: [ThemeSong]
    /// Playlists the user sees, in display order.
    public var playlists: [ThemePlaylist]

    public init<Library: SongLibrary>(_ library: Library) {
        songs = library.songs.map(ThemeSong.init)
        playlists = library.playlists.map(ThemePlaylist.init)
    }
}

/// What a search found. Songs are sent whole, so a theme can show them
/// without looking them up; playlists by ID, from the library already sent.
public struct ThemeSearchResults: Codable, Equatable, Sendable {
    public struct Artist: Codable, Equatable, Sendable {
        public var name: String
        public var songCount: Int
    }

    public struct Album: Codable, Equatable, Sendable {
        public var title: String
        public var artist: String
        public var songCount: Int
    }

    /// The text that was searched for, so a theme can drop late answers.
    public var text: String
    public var songs: [ThemeSong]
    /// How many songs matched before the limit.
    public var songMatches: Int
    public var artists: [Artist]
    public var albums: [Album]
    public var playlistIDs: [String]

    public init(text: String, results: SearchResults) {
        self.text = text
        songs = results.songs.map(ThemeSong.init)
        songMatches = results.songMatches
        artists = results.artists.map { Artist(name: $0.name, songCount: $0.songCount) }
        albums = results.albums.map { Album(title: $0.title, artist: $0.artist, songCount: $0.songCount) }
        playlistIDs = results.playlists.map(\.id)
    }
}

/// A message from the app to the theme. As JSON it is
/// `{"kind": "state", "version": 1, "data": {...}}`.
public enum ThemeMessage: Equatable, Sendable {
    case state(ThemeState)
    case library(ThemeLibrary)
    case search(ThemeSearchResults)
    /// Something went wrong that the theme should show, e.g. no access to the library.
    case notice(String)

    public var kind: String {
        switch self {
        case .state: return "state"
        case .library: return "library"
        case .search: return "search"
        case .notice: return "notice"
        }
    }

    /// The message as JSON.
    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// JavaScript that hands the message to the theme, for a web view's
    /// `evaluateJavaScript`. Does nothing if the theme hasn't loaded yet.
    public func javaScript() throws -> String {
        // JSON is a JavaScript expression, apart from two line separators
        // that older engines refuse inside strings.
        let json = String(decoding: try json(), as: UTF8.self)
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        return "window.lunoamp && window.lunoamp.receive && window.lunoamp.receive(\(json));"
    }
}

extension ThemeMessage: Encodable {
    private enum Keys: String, CodingKey { case kind, version, data }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Keys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(ThemeBridge.version, forKey: .version)
        switch self {
        case .state(let state): try container.encode(state, forKey: .data)
        case .library(let library): try container.encode(library, forKey: .data)
        case .search(let results): try container.encode(results, forKey: .data)
        case .notice(let text): try container.encode(text, forKey: .data)
        }
    }
}

// MARK: - Theme to app

/// A command from the theme to the app. As JSON it is an object with a
/// `type`, plus the fields that type needs:
///
/// | type | fields |
/// | --- | --- |
/// | `playPause`, `play`, `pause`, `next`, `previous`, `restart` | none |
/// | `seek` | `seconds` |
/// | `playSongs` | `songIDs`, `index` (from 0, default 0), `source` (`songs`, `playlist`, `search` or `radio`, default `songs`), `playlistID` for a playlist, `query` for a search |
/// | `startRadio` | `songID` (optional, default the current song) |
/// | `search` | `text` |
/// | `requestState`, `requestLibrary` | none |
public enum ThemeCommand: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        case songs
        case playlist(id: String)
        case search(query: String)
        case radio
    }

    case playPause, play, pause, next, previous, restart
    case seek(seconds: Double)
    case playSongs(songIDs: [String], index: Int, source: Source)
    case startRadio(songID: String?)
    case search(text: String)
    case requestState
    case requestLibrary

    /// Reads a command from JSON.
    public init(json: Data) throws {
        self = try JSONDecoder().decode(ThemeCommand.self, from: json)
    }

    /// Reads a command from what a web view's script message handler
    /// receives: the object the theme posted, as dictionaries and arrays.
    public init(messageBody: Any) throws {
        guard JSONSerialization.isValidJSONObject(messageBody) else {
            throw ThemeCommandError.notAnObject
        }
        try self.init(json: try JSONSerialization.data(withJSONObject: messageBody))
    }
}

public enum ThemeCommandError: Error, Equatable, CustomStringConvertible {
    case notAnObject
    case unknownType(String)
    case unknownSource(String)
    case missingField(type: String, field: String)

    public var description: String {
        switch self {
        case .notAnObject:
            return "A theme command must be an object with a type, e.g. {type: \"next\"}."
        case .unknownType(let type):
            return "The app doesn't know the theme command \"\(type)\"."
        case .unknownSource(let source):
            return "The app doesn't know the song source \"\(source)\"."
        case .missingField(let type, let field):
            return "The theme command \"\(type)\" needs \"\(field)\"."
        }
    }
}

extension ThemeCommand: Codable {
    private enum Keys: String, CodingKey {
        case type, seconds, songIDs, index, source, playlistID, query, songID, text
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let type = try c.decode(String.self, forKey: .type)

        func required<T: Decodable>(_ key: Keys, _: T.Type) throws -> T {
            guard let value = try c.decodeIfPresent(T.self, forKey: key) else {
                throw ThemeCommandError.missingField(type: type, field: key.rawValue)
            }
            return value
        }

        switch type {
        case "playPause": self = .playPause
        case "play": self = .play
        case "pause": self = .pause
        case "next": self = .next
        case "previous": self = .previous
        case "restart": self = .restart
        case "seek": self = .seek(seconds: try required(.seconds, Double.self))
        case "playSongs":
            let ids = try required(.songIDs, [String].self)
            let index = try c.decodeIfPresent(Int.self, forKey: .index) ?? 0
            let source: Source
            switch try c.decodeIfPresent(String.self, forKey: .source) ?? "songs" {
            case "songs": source = .songs
            case "playlist": source = .playlist(id: try required(.playlistID, String.self))
            case "search": source = .search(query: try c.decodeIfPresent(String.self, forKey: .query) ?? "")
            case "radio": source = .radio
            case let other: throw ThemeCommandError.unknownSource(other)
            }
            self = .playSongs(songIDs: ids, index: index, source: source)
        case "startRadio": self = .startRadio(songID: try c.decodeIfPresent(String.self, forKey: .songID))
        case "search": self = .search(text: try required(.text, String.self))
        case "requestState": self = .requestState
        case "requestLibrary": self = .requestLibrary
        default: throw ThemeCommandError.unknownType(type)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .playPause: try c.encode("playPause", forKey: .type)
        case .play: try c.encode("play", forKey: .type)
        case .pause: try c.encode("pause", forKey: .type)
        case .next: try c.encode("next", forKey: .type)
        case .previous: try c.encode("previous", forKey: .type)
        case .restart: try c.encode("restart", forKey: .type)
        case .seek(let seconds):
            try c.encode("seek", forKey: .type)
            try c.encode(seconds, forKey: .seconds)
        case .playSongs(let ids, let index, let source):
            try c.encode("playSongs", forKey: .type)
            try c.encode(ids, forKey: .songIDs)
            try c.encode(index, forKey: .index)
            switch source {
            case .songs: try c.encode("songs", forKey: .source)
            case .playlist(let id):
                try c.encode("playlist", forKey: .source)
                try c.encode(id, forKey: .playlistID)
            case .search(let query):
                try c.encode("search", forKey: .source)
                try c.encode(query, forKey: .query)
            case .radio: try c.encode("radio", forKey: .source)
            }
        case .startRadio(let songID):
            try c.encode("startRadio", forKey: .type)
            try c.encodeIfPresent(songID, forKey: .songID)
        case .search(let text):
            try c.encode("search", forKey: .type)
            try c.encode(text, forKey: .text)
        case .requestState: try c.encode("requestState", forKey: .type)
        case .requestLibrary: try c.encode("requestLibrary", forKey: .type)
        }
    }
}
