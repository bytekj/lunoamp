import Foundation
import iTunesLibrary
import LunoampKit

/// A snapshot of the Music app's library, read with iTunesLibrary and
/// shaped for the player screens. This is the Mac's `SongLibrary`.
final class LibraryStore: SongLibrary {
    typealias Song = LibrarySong
    typealias Playlist = LibraryPlaylist

    /// Music only, sorted by artist, album and track.
    let songs: [Song]
    /// Every media item, by persistent ID.
    let songsByID: [String: Song]
    /// Playlists the user sees, sorted by name, without folders.
    private(set) var playlists: [Playlist]
    /// Every playlist including the whole library and built-in ones, by persistent ID.
    private(set) var allPlaylists: [String: Playlist]
    let reportLines: [String]

    init() throws {
        let library = try LibraryReport.openLibrary()

        var byID: [String: Song] = [:]
        var sortable: [(song: Song, key: (String, String, Int, Int))] = []
        for item in library.allMediaItems {
            let song = Song(
                id: Self.hex(item.persistentID),
                title: item.title,
                artist: item.artist?.name ?? "Unknown Artist",
                album: item.album.title ?? "",
                genre: item.genre,
                year: item.year,
                durationMs: item.totalTime,
                isMusic: item.mediaKind == .kindSong,
                location: item.locationType == .file ? item.location?.path : nil
            )
            byID[song.id] = song
            if song.isMusic {
                let artistKey = (item.album.albumArtist ?? song.artist).lowercased()
                sortable.append((song, (artistKey, song.album.lowercased(), item.album.discNumber, item.trackNumber)))
            }
        }
        songsByID = byID
        songs = sortable.sorted { $0.key < $1.key }.map(\.song)

        var everything: [String: Playlist] = [:]
        var visible: [Playlist] = []
        for list in library.allPlaylists {
            let playlist = Playlist(
                id: Self.hex(list.persistentID),
                name: list.isPrimary ? "Library" : list.name,
                kind: Self.kindName(list.kind),
                songIDs: list.items.map { Self.hex($0.persistentID) }
            )
            everything[playlist.id] = playlist
            if !list.isPrimary, list.distinguishedKind.rawValue == 0, list.isVisible, list.kind != .folder {
                visible.append(playlist)
            }
        }
        allPlaylists = everything
        playlists = Self.sortedByName(visible)

        reportLines = LibraryReport.make(from: library, top: 15, includeAllMedia: false)
            .text(showPlaylists: false)
            .components(separatedBy: "\n")
    }

    /// Puts a new or changed playlist into this snapshot after lunoamp changed
    /// it in Music. Music saves its library file a little later, so reading
    /// the library again straight away could still show the old playlist.
    func update(_ playlist: Playlist) {
        allPlaylists[playlist.id] = playlist
        if let index = playlists.firstIndex(where: { $0.id == playlist.id }) {
            playlists[index] = playlist
        } else {
            playlists.append(playlist)
        }
        playlists = Self.sortedByName(playlists)
    }

    /// Takes a deleted playlist out of this snapshot.
    func removePlaylist(id: String) {
        allPlaylists[id] = nil
        playlists.removeAll { $0.id == id }
    }

    private static func sortedByName(_ list: [Playlist]) -> [Playlist] {
        list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The Music app's AppleScript persistent ID format: 16 uppercase hex digits.
    static func hex(_ id: NSNumber) -> String {
        String(format: "%016llX", id.uint64Value)
    }

    private static func kindName(_ kind: ITLibPlaylistKind) -> String {
        switch kind {
        case .smart: return "smart"
        case .folder: return "folder"
        case .genius: return "genius"
        default: return "playlist"
        }
    }
}
