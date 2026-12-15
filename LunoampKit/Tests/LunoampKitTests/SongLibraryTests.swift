import XCTest
@testable import LunoampKit

final class SongLibraryTests: XCTestCase {
    func testInMemoryLibraryKeepsMusicInListButEverythingByID() {
        let song = LibrarySong(id: "1", title: "Song", artist: "A", album: "X")
        let podcast = LibrarySong(id: "2", title: "Episode", artist: "Host", album: "Show", isMusic: false)
        let library = InMemorySongLibrary(songs: [song, podcast])
        XCTAssertEqual(library.songs, [song])
        XCTAssertEqual(library.songsByID.count, 2)
    }

    func testSongsInPlaylistKeepOrderAndSkipUnknownIDs() {
        let a = LibrarySong(id: "A", title: "a", artist: "x", album: "")
        let b = LibrarySong(id: "B", title: "b", artist: "x", album: "")
        let list = LibraryPlaylist(id: "P", name: "Mix", songIDs: ["B", "missing", "A"])
        let library = InMemorySongLibrary(songs: [a, b], playlists: [list])
        XCTAssertEqual(library.songs(in: list), [b, a])
        XCTAssertEqual(library.allPlaylists["P"], list)
    }

    func testPositionMovesOnlyWhilePlaying() {
        let start = Date(timeIntervalSince1970: 1000)
        var state = PlaybackState(status: .playing, duration: 200, position: 10, readAt: start)
        XCTAssertEqual(state.currentPosition(now: start.addingTimeInterval(5)), 15, accuracy: 0.001)
        XCTAssertEqual(state.currentPosition(now: start.addingTimeInterval(500)), 200, accuracy: 0.001)
        state.status = .paused
        XCTAssertEqual(state.currentPosition(now: start.addingTimeInterval(5)), 10, accuracy: 0.001)
    }
}
