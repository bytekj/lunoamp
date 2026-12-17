import Foundation
import MediaPlayer
import LunoampKit

/// Reads the Music library on this iPhone with Apple's MediaPlayer framework
/// and hands lunoamp the same shapes the Mac player uses.
///
/// MediaPlayer needs no paid Apple Developer account: only the user's
/// permission (the "Media & Apple Music" switch in Settings). It sees songs
/// in the library, including Apple Music songs added to it, but not Apple
/// Music's catalogue; that would need MusicKit.
enum MediaLibraryReader {
    enum Access: Equatable {
        case allowed
        case denied
        /// Screen Time or a work profile doesn't allow it.
        case restricted
        case notAsked
    }

    static var access: Access {
        convert(MPMediaLibrary.authorizationStatus())
    }

    /// Shows iOS's permission prompt the first time; afterwards returns the answer given.
    static func requestAccess() async -> Access {
        if access != .notAsked { return access }
        return await withCheckedContinuation { continuation in
            MPMediaLibrary.requestAuthorization { status in
                continuation.resume(returning: convert(status))
            }
        }
    }

    private static func convert(_ status: MPMediaLibraryAuthorizationStatus) -> Access {
        switch status {
        case .authorized: return .allowed
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notAsked
        @unknown default: return .denied
        }
    }

    /// A snapshot of the library, plus the MediaPlayer items behind it so the
    /// player can queue them. Reading a big library takes a moment, so call
    /// this off the main thread. MediaPlayer's items are only read after
    /// they're made, so handing the snapshot between threads is safe.
    struct Snapshot: @unchecked Sendable {
        let library: InMemorySongLibrary
        let items: [String: MPMediaItem]
        let playlistItems: [String: [MPMediaItem]]
    }

    static func read() -> Snapshot {
        var sortable: [(song: LibrarySong, key: (String, String, Int, Int))] = []
        var items: [String: MPMediaItem] = [:]
        for item in MPMediaQuery.songs().items ?? [] {
            let song = LibrarySong(
                id: hex(item.persistentID),
                title: item.title ?? "Untitled",
                artist: item.artist ?? "Unknown Artist",
                album: item.albumTitle ?? "",
                genre: item.genre ?? "",
                year: year(of: item),
                durationMs: Int((item.playbackDuration * 1000).rounded()),
                isMusic: item.mediaType.contains(.music),
                // iOS gives apps no file paths for library songs.
                location: nil
            )
            items[song.id] = item
            let artistKey = (item.albumArtist ?? song.artist).lowercased()
            sortable.append((song, (artistKey, song.album.lowercased(), item.discNumber, item.albumTrackNumber)))
        }
        let songs = sortable.sorted { $0.key < $1.key }.map(\.song)

        var playlists: [LibraryPlaylist] = []
        var playlistItems: [String: [MPMediaItem]] = [:]
        let lists = (MPMediaQuery.playlists().collections ?? []).compactMap { $0 as? MPMediaPlaylist }
        for list in lists {
            let id = hex(list.persistentID)
            playlists.append(LibraryPlaylist(
                id: id,
                name: list.name ?? "Playlist",
                kind: kind(of: list),
                songIDs: list.items.map { hex($0.persistentID) }
            ))
            playlistItems[id] = list.items
        }
        playlists.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        return Snapshot(
            library: InMemorySongLibrary(songs: songs, playlists: playlists),
            items: items,
            playlistItems: playlistItems
        )
    }

    /// The same 16 hex digits the Mac player uses for persistent IDs.
    static func hex(_ id: MPMediaEntityPersistentID) -> String {
        String(format: "%016llX", id)
    }

    private static func year(of item: MPMediaItem) -> Int {
        guard let date = item.releaseDate else { return 0 }
        return Calendar(identifier: .gregorian).component(.year, from: date)
    }

    private static func kind(of list: MPMediaPlaylist) -> String {
        if list.playlistAttributes.contains(.smart) { return "smart" }
        if list.playlistAttributes.contains(.genius) { return "genius" }
        return "playlist"
    }
}
