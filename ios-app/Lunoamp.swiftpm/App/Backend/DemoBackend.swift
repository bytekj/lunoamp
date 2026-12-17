import Foundation
import LunoampKit

/// Made-up songs for the simulator, previews and trying themes.
enum DemoLibrary {
    static func make() -> InMemorySongLibrary {
        let rows: [(String, String, String, String, Int, Int)] = [
            ("Morning Signal", "Lantern Ferry", "Static Gardens", "Indie", 2019, 214),
            ("Tidewater", "Lantern Ferry", "Static Gardens", "Indie", 2019, 187),
            ("Neon Monsoon", "Mahim Line", "Local Train", "Electronic", 2022, 246),
            ("Platform Four", "Mahim Line", "Local Train", "Electronic", 2022, 201),
            ("Sea Link at Night", "Mahim Line", "Local Train", "Electronic", 2022, 263),
            ("Copper Sky", "Juniper Avenue", "Long Weekend", "Rock", 2015, 228),
            ("Second Wind", "Juniper Avenue", "Long Weekend", "Rock", 2015, 195),
            ("Slow Orbit", "Satellite Choir", "Low Earth", "Ambient", 2021, 312),
            ("Countdown", "Satellite Choir", "Low Earth", "Ambient", 2021, 274),
            ("Raga for Rain", "Anaya Rao", "Monsoon Sessions", "Classical", 2018, 402),
            ("Evening Tanpura", "Anaya Rao", "Monsoon Sessions", "Classical", 2018, 356),
            ("Pixel Heart", "Bit Parade", "Eight Bit Summer", "Chiptune", 2020, 168),
        ]
        let songs = rows.enumerated().map { index, row in
            LibrarySong(
                id: String(format: "DEMO%012lX", index + 1),
                title: row.0, artist: row.1, album: row.2, genre: row.3,
                year: row.4, durationMs: row.5 * 1000
            )
        }
        let ids = songs.map(\.id)
        let playlists = [
            LibraryPlaylist(id: "DEMOPLAYLIST0001", name: "Commute", songIDs: [ids[2], ids[3], ids[4], ids[11], ids[0]]),
            LibraryPlaylist(id: "DEMOPLAYLIST0002", name: "Late Evening", songIDs: [ids[7], ids[8], ids[9], ids[10]]),
            LibraryPlaylist(id: "DEMOPLAYLIST0003", name: "Recently Played", kind: "smart", songIDs: [ids[5], ids[1], ids[6]]),
        ]
        return InMemorySongLibrary(songs: songs, playlists: playlists)
    }
}

/// A pretend player for the demo library: keeps time, moves through its
/// queue and plays no sound.
final class DemoPlayer: PhonePlayer {
    private(set) var lastError: String?
    private let library: InMemorySongLibrary
    private var queue: [String] = []
    private var index = 0
    private var isPlaying = false
    /// Seconds into the song when `since` was taken.
    private var position: Double = 0
    private var since = Date()

    init(library: InMemorySongLibrary) {
        self.library = library
    }

    private var current: LibrarySong? {
        queue.indices.contains(index) ? library.songsByID[queue[index]] : nil
    }

    private var duration: Double {
        Double(current?.durationMs ?? 0) / 1000
    }

    private func elapsed(now: Date = Date()) -> Double {
        isPlaying ? position + now.timeIntervalSince(since) : position
    }

    func state() -> PlaybackState {
        advanceIfFinished()
        guard let song = current else { return PlaybackState(status: .stopped) }
        return PlaybackState(
            status: isPlaying ? .playing : .paused,
            trackID: song.id, title: song.title, artist: song.artist, album: song.album,
            duration: duration, position: min(duration, elapsed()), readAt: Date()
        )
    }

    /// Moves on when a song's time is up, the way a real player would.
    private func advanceIfFinished() {
        while isPlaying, current != nil, elapsed() >= duration {
            let overrun = elapsed() - duration
            if index + 1 < queue.count {
                index += 1
                position = overrun
                since = Date()
            } else {
                isPlaying = false
                position = duration
            }
        }
    }

    func playPause() {
        guard current != nil else { return }
        position = min(duration, elapsed())
        since = Date()
        isPlaying.toggle()
    }

    func next() {
        guard index + 1 < queue.count else { return }
        index += 1
        startSong()
    }

    func previous() {
        // Like most players: back to the start first, then the song before.
        if elapsed() < 3, index > 0 { index -= 1 }
        startSong()
    }

    func restartSong() {
        startSong()
    }

    func seek(to seconds: Double) {
        position = min(max(0, seconds), duration)
        since = Date()
    }

    func play(trackID: String, inPlaylist playlistID: String?) {
        let ids = playlistID.flatMap { library.allPlaylists[$0]?.songIDs } ?? [trackID]
        play(songIDs: ids, startingAt: ids.firstIndex(of: trackID) ?? 0)
    }

    func play(songIDs: [String], startingAt index: Int) {
        queue = songIDs.filter { library.songsByID[$0] != nil }
        let wanted = songIDs.indices.contains(index) ? songIDs[index] : nil
        self.index = wanted.flatMap { queue.firstIndex(of: $0) } ?? 0
        startSong()
    }

    private func startSong() {
        position = 0
        since = Date()
        isPlaying = current != nil
    }
}
