/// One song in the user's library.
///
/// Named `LibrarySong` rather than `Song` so it doesn't clash with MusicKit's
/// `Song` in apps that import both.
public struct LibrarySong: Hashable, Sendable, Identifiable {
    /// Stable ID from the source. On the Mac this is the Music app's
    /// persistent ID as 16 uppercase hex digits.
    public let id: String
    public let title: String
    public let artist: String
    public let album: String
    public let genre: String
    /// Release year, or 0 when unknown.
    public let year: Int
    public let durationMs: Int
    /// False for videos, podcasts, audiobooks and other non-music items.
    public let isMusic: Bool
    /// Path of the song's file on this device, or nil when it has none
    /// (streamed or cloud only). Used when exporting playlists to M3U.
    public let location: String?

    public init(
        id: String, title: String, artist: String, album: String,
        genre: String = "", year: Int = 0, durationMs: Int = 0, isMusic: Bool = true,
        location: String? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.genre = genre
        self.year = year
        self.durationMs = durationMs
        self.isMusic = isMusic
        self.location = location
    }
}

/// A playlist and the IDs of its songs, in order.
public struct LibraryPlaylist: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    /// "playlist", "smart", "folder" or "genius".
    public let kind: String
    public let songIDs: [String]

    public init(id: String, name: String, kind: String = "playlist", songIDs: [String]) {
        self.id = id
        self.name = name
        self.kind = kind
        self.songIDs = songIDs
    }

    /// Only ordinary playlists can be changed. Smart and Genius playlists are
    /// filled by the player, and folders hold playlists, not songs.
    public var isEditable: Bool { kind == "playlist" }

    /// The same playlist with other songs, e.g. after an edit.
    public func with(songIDs: [String]) -> LibraryPlaylist {
        LibraryPlaylist(id: id, name: name, kind: kind, songIDs: songIDs)
    }

    /// The same playlist with another name.
    public func with(name: String) -> LibraryPlaylist {
        LibraryPlaylist(id: id, name: name, kind: kind, songIDs: songIDs)
    }
}
