import Foundation

/// File formats a playlist can be saved as.
public enum PlaylistExportFormat: String, CaseIterable, Sendable {
    /// Extended M3U in UTF-8: a list of file paths that most players open,
    /// including VLC, foobar2000 and the Music app's own File > Library > Import.
    case m3u8
    /// lunoamp's JSON: every song's details, including songs with no file,
    /// so the list can be rebuilt later on another device.
    case json

    public var fileExtension: String { rawValue }
}

/// A playlist written out as M3U or JSON.
public struct PlaylistExport: Sendable {
    /// The file's contents.
    public let text: String
    /// How many songs the file lists.
    public let songCount: Int
    /// Songs left out of an M3U file because they have no file on this
    /// device (streamed from Apple Music or in the cloud only). JSON keeps them.
    public let withoutFile: [LibrarySong]

    public static func make(
        _ playlist: LibraryPlaylist, songs: [LibrarySong],
        format: PlaylistExportFormat, exportedAt: Date? = nil
    ) throws -> PlaylistExport {
        switch format {
        case .m3u8: return m3u8(playlist, songs: songs)
        case .json: return try json(playlist, songs: songs, exportedAt: exportedAt)
        }
    }

    /// A safe file name for the playlist: no slashes or colons, not hidden.
    public static func fileName(for name: String, format: PlaylistExportFormat) -> String {
        let unsafe: Set<Character> = ["/", ":", "\\", "\0"]
        var base = String(name.map { unsafe.contains($0) || $0.isNewline ? "-" : $0 })
            .trimmingCharacters(in: .whitespaces)
        while base.hasPrefix(".") { base.removeFirst() }
        if base.isEmpty { base = "playlist" }
        return base + "." + format.fileExtension
    }

    // MARK: - M3U

    private static func m3u8(_ playlist: LibraryPlaylist, songs: [LibrarySong]) -> PlaylistExport {
        var lines = ["#EXTM3U", "#PLAYLIST:\(oneLine(playlist.name))"]
        var written = 0
        var missing: [LibrarySong] = []
        for song in songs {
            let label = oneLine("\(song.artist) - \(song.title)")
            guard let path = song.location, !path.isEmpty else {
                lines.append("# Not a file on this device (Apple Music or cloud only): \(label)")
                missing.append(song)
                continue
            }
            let seconds = song.durationMs > 0 ? song.durationMs / 1000 : -1
            lines.append("#EXTINF:\(seconds),\(label)")
            lines.append(oneLine(path))
            written += 1
        }
        return PlaylistExport(text: lines.joined(separator: "\n") + "\n", songCount: written, withoutFile: missing)
    }

    private static func oneLine(_ s: String) -> String {
        String(s.map { $0.isNewline ? " " : $0 })
    }

    // MARK: - JSON

    private static func json(_ playlist: LibraryPlaylist, songs: [LibrarySong], exportedAt: Date?) throws -> PlaylistExport {
        let file = ExportedPlaylist(
            id: playlist.id, name: playlist.name, exportedAt: exportedAt,
            songs: songs.map(ExportedPlaylist.Song.init)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(file)
        return PlaylistExport(text: String(decoding: data, as: UTF8.self) + "\n", songCount: songs.count, withoutFile: [])
    }
}

/// The JSON a playlist is exported as. Codable, so an app can read it back.
public struct ExportedPlaylist: Codable, Equatable, Sendable {
    public struct Song: Codable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var artist: String
        public var album: String
        public var genre: String
        /// Missing when the year isn't known.
        public var year: Int?
        public var durationMs: Int
        /// Missing when the song has no file on the device it was exported from.
        public var location: String?

        public init(_ song: LibrarySong) {
            id = song.id
            title = song.title
            artist = song.artist
            album = song.album
            genre = song.genre
            year = song.year > 0 ? song.year : nil
            durationMs = song.durationMs
            location = song.location
        }
    }

    /// Always "lunoamp-playlist", so the file says what it is.
    public var format = "lunoamp-playlist"
    public var version = 1
    public var id: String
    public var name: String
    public var exportedAt: Date?
    public var songs: [Song]

    public init(id: String, name: String, exportedAt: Date? = nil, songs: [Song]) {
        self.id = id
        self.name = name
        self.exportedAt = exportedAt
        self.songs = songs
    }
}
