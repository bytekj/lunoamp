import Foundation
import iTunesLibrary

/// A snapshot of the Music library, shaped for the player screens.
final class LibraryStore {
    struct Song {
        let id: String
        let title: String
        let artist: String
        let album: String
        let genre: String
        let year: Int
        let durationMs: Int
        let isMusic: Bool
    }

    struct Playlist {
        let id: String
        let name: String
        let kind: String
        let songIDs: [String]
    }

    /// Music only, sorted by artist, album and track.
    let songs: [Song]
    /// Every media item, by persistent ID.
    let songsByID: [String: Song]
    /// Playlists the user sees, sorted by name, without folders.
    let playlists: [Playlist]
    /// Every playlist including the whole library and built-in ones, by persistent ID.
    let allPlaylists: [String: Playlist]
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
                isMusic: item.mediaKind == .kindSong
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
        playlists = visible.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        reportLines = LibraryReport.make(from: library, top: 15, includeAllMedia: false)
            .text(showPlaylists: false)
            .components(separatedBy: "\n")
    }

    func songs(in playlist: Playlist) -> [Song] {
        playlist.songIDs.compactMap { songsByID[$0] }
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
