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

    public init(
        id: String, title: String, artist: String, album: String,
        genre: String = "", year: Int = 0, durationMs: Int = 0, isMusic: Bool = true
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.genre = genre
        self.year = year
        self.durationMs = durationMs
        self.isMusic = isMusic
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
}
