import Foundation

/// What lunoamp is playing through: a playlist, the song list, or a radio.
/// lunoamp keeps this queue itself and tells Music which song to play next,
/// so next and previous stay inside the list you started from.
struct PlayQueue {
    enum Source: Equatable {
        case playlist(id: String, name: String)
        case songs
        case radio(seed: String)
    }

    var source: Source
    var songIDs: [String]
    var index: Int

    var currentID: String? { songIDs.indices.contains(index) ? songIDs[index] : nil }
    var nextID: String? { songIDs.indices.contains(index + 1) ? songIDs[index + 1] : nil }

    /// The playlist Music should play the song in, so Music's own controls agree.
    var musicPlaylistID: String? {
        if case .playlist(let id, _) = source { return id }
        return nil
    }

    var title: String {
        switch source {
        case .playlist(_, let name): return "Playlist: \(name)"
        case .songs: return "All songs"
        case .radio(let seed): return "Radio from \(seed)"
        }
    }

    var isRadio: Bool {
        if case .radio = source { return true }
        return false
    }
}

/// Builds a radio from the user's own library: songs by the same artist and
/// in the same genre, close in year, mixed so one artist doesn't repeat back to back.
///
/// Music's scripting can't start an Apple Music station or read Up Next,
/// so this is lunoamp's own radio, made from songs you already have.
enum RadioBuilder {
    static func songs(
        seedID: String?, seedTitle: String, seedArtist: String,
        from store: LibraryStore, excluding used: Set<String>, count: Int = 40
    ) -> [LibraryStore.Song] {
        let seed = seedID.flatMap { store.songsByID[$0] }
        let artist = (seed?.artist ?? seedArtist).lowercased()
        var genres = Set<String>()
        if let genre = seed?.genre, !genre.isEmpty {
            genres.insert(genre.lowercased())
        } else {
            // Not in the library (e.g. streaming): use the artist's genres.
            for song in store.songs where song.artist.lowercased() == artist && !song.genre.isEmpty {
                genres.insert(song.genre.lowercased())
            }
        }
        let year = seed?.year ?? 0

        let candidates = store.songs.filter { song in
            song.id != seedID && !used.contains(song.id)
                && (song.artist.lowercased() == artist || genres.contains(song.genre.lowercased()))
        }

        // Score: same artist and close years rank higher, with randomness on top.
        let scored = candidates.map { song -> (LibraryStore.Song, Double) in
            var score = Double.random(in: 0...1)
            if song.artist.lowercased() == artist { score += 0.35 }
            if year > 0, song.year > 0 { score += max(0, 0.4 - Double(abs(song.year - year)) * 0.04) }
            return (song, score)
        }
        var pool = scored.sorted { $0.1 > $1.1 }.map(\.0)

        // Mix: avoid the same artist twice in a row, and the seed artist at most every third song.
        var result: [LibraryStore.Song] = []
        var lastArtist = artist
        var sinceSeedArtist = 0
        while result.count < count, !pool.isEmpty {
            let pick = pool.firstIndex {
                let a = $0.artist.lowercased()
                return a != lastArtist && (a != artist || sinceSeedArtist >= 2)
            } ?? 0
            let song = pool.remove(at: pick)
            let a = song.artist.lowercased()
            sinceSeedArtist = a == artist ? 0 : sinceSeedArtist + 1
            lastArtist = a
            result.append(song)
        }
        return result
    }
}
