/// Where songs and playlists come from. The Mac player reads the Music app's
/// library with Apple's iTunesLibrary framework; an iPhone app would read it
/// with MusicKit. Both hand the rest of lunoamp the same shapes.
public protocol SongLibrary {
    /// Music only, in the order the app should list them.
    var songs: [LibrarySong] { get }
    /// Every item, music or not, by ID.
    var songsByID: [String: LibrarySong] { get }
    /// Playlists the user sees, in display order.
    var playlists: [LibraryPlaylist] { get }
    /// Every playlist, including built-in ones, by ID.
    var allPlaylists: [String: LibraryPlaylist] { get }
}

extension SongLibrary {
    /// The songs of a playlist, skipping IDs the library doesn't know.
    public func songs(in playlist: LibraryPlaylist) -> [LibrarySong] {
        playlist.songIDs.compactMap { songsByID[$0] }
    }
}

/// A library held in memory: for tests, previews and UI work without a
/// real Music library.
public struct InMemorySongLibrary: SongLibrary {
    public let songs: [LibrarySong]
    public let songsByID: [String: LibrarySong]
    public let playlists: [LibraryPlaylist]
    public let allPlaylists: [String: LibraryPlaylist]

    public init(songs: [LibrarySong], playlists: [LibraryPlaylist] = []) {
        self.songs = songs.filter(\.isMusic)
        self.songsByID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.playlists = playlists
        self.allPlaylists = Dictionary(playlists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
