import XCTest
@testable import LunoampKit

final class PlayQueueTests: XCTestCase {
    func testCurrentAndNext() {
        var queue = PlayQueue(source: .songs, songIDs: ["A", "B", "C"], index: 0)
        XCTAssertEqual(queue.currentID, "A")
        XCTAssertEqual(queue.nextID, "B")
        queue.index = 2
        XCTAssertEqual(queue.currentID, "C")
        XCTAssertNil(queue.nextID)
        queue.index = 5
        XCTAssertNil(queue.currentID)
    }

    func testPlaylistSourceTellsThePlayerWhichPlaylist() {
        let queue = PlayQueue(source: .playlist(id: "P1", name: "Road trip"), songIDs: ["A"], index: 0)
        XCTAssertEqual(queue.musicPlaylistID, "P1")
        XCTAssertEqual(queue.title, "Playlist: Road trip")
        XCTAssertFalse(queue.isRadio)
    }

    func testRadioAndSongsHaveNoMusicPlaylist() {
        let radio = PlayQueue(source: .radio(seed: "Song"), songIDs: [], index: 0)
        XCTAssertNil(radio.musicPlaylistID)
        XCTAssertTrue(radio.isRadio)
        XCTAssertEqual(radio.title, "Radio from Song")
        XCTAssertEqual(PlayQueue(source: .songs, songIDs: [], index: 0).title, "All songs")
    }

    func testSearchResultsQueue() {
        let queue = PlayQueue(source: .search(query: "queen"), songIDs: ["A", "B"], index: 0)
        XCTAssertEqual(queue.title, "Search: queen")
        XCTAssertNil(queue.musicPlaylistID)
        XCTAssertEqual(queue.nextID, "B")
    }
}
