import XCTest
@testable import LunoampKit

final class ThemeBridgeTests: XCTestCase {
    private func command(_ json: String) throws -> ThemeCommand {
        try ThemeCommand(json: Data(json.utf8))
    }

    func testSimpleCommands() throws {
        XCTAssertEqual(try command(#"{"type":"next"}"#), .next)
        XCTAssertEqual(try command(#"{"type":"playPause"}"#), .playPause)
        XCTAssertEqual(try command(#"{"type":"seek","seconds":42.5}"#), .seek(seconds: 42.5))
        XCTAssertEqual(try command(#"{"type":"search","text":"queen"}"#), .search(text: "queen"))
        XCTAssertEqual(try command(#"{"type":"startRadio"}"#), .startRadio(songID: nil))
        XCTAssertEqual(try command(#"{"type":"requestLibrary"}"#), .requestLibrary)
    }

    func testPlaySongsDefaultsAndSources() throws {
        XCTAssertEqual(try command(#"{"type":"playSongs","songIDs":["A","B"]}"#),
                       .playSongs(songIDs: ["A", "B"], index: 0, source: .songs))
        XCTAssertEqual(
            try command(#"{"type":"playSongs","songIDs":["A","B"],"index":1,"source":"playlist","playlistID":"P1"}"#),
            .playSongs(songIDs: ["A", "B"], index: 1, source: .playlist(id: "P1")))
        XCTAssertEqual(
            try command(#"{"type":"playSongs","songIDs":["A"],"source":"search","query":"opera"}"#),
            .playSongs(songIDs: ["A"], index: 0, source: .search(query: "opera")))
    }

    func testBadCommandsSayWhatIsWrong() {
        XCTAssertThrowsError(try command(#"{"type":"dance"}"#)) {
            XCTAssertEqual($0 as? ThemeCommandError, .unknownType("dance"))
        }
        XCTAssertThrowsError(try command(#"{"type":"seek"}"#)) {
            XCTAssertEqual($0 as? ThemeCommandError, .missingField(type: "seek", field: "seconds"))
        }
        XCTAssertThrowsError(try command(#"{"type":"playSongs","songIDs":[],"source":"playlist"}"#)) {
            XCTAssertEqual($0 as? ThemeCommandError, .missingField(type: "playSongs", field: "playlistID"))
        }
        XCTAssertThrowsError(try command(#"{"type":"playSongs","songIDs":[],"source":"tape"}"#)) {
            XCTAssertEqual($0 as? ThemeCommandError, .unknownSource("tape"))
        }
        XCTAssertThrowsError(try ThemeCommand(messageBody: "next")) {
            XCTAssertEqual($0 as? ThemeCommandError, .notAnObject)
        }
    }

    func testMessageBodyFromAWebView() throws {
        // A web view hands the posted object over as dictionaries and arrays.
        let body: [String: Any] = ["type": "playSongs", "songIDs": ["A", "B", "C"], "index": 2]
        XCTAssertEqual(try ThemeCommand(messageBody: body),
                       .playSongs(songIDs: ["A", "B", "C"], index: 2, source: .songs))
    }

    func testCommandsSurviveARoundTrip() throws {
        let commands: [ThemeCommand] = [
            .play, .pause, .previous, .restart, .requestState,
            .seek(seconds: 3),
            .playSongs(songIDs: ["A"], index: 0, source: .radio),
            .playSongs(songIDs: ["A", "B"], index: 1, source: .playlist(id: "P")),
            .startRadio(songID: "A"),
        ]
        for original in commands {
            let data = try JSONEncoder().encode(original)
            XCTAssertEqual(try ThemeCommand(json: data), original)
        }
    }

    func testStateFromPlayback() throws {
        let readAt = Date(timeIntervalSince1970: 1_700_000_000.25)
        let playback = PlaybackState(status: .playing, trackID: "A", title: "Song A", artist: "Artist",
                                     album: "Album", duration: 200, position: 12, readAt: readAt)
        let queue = PlayQueue(source: .songs, songIDs: ["A", "B"], index: 0)
        let state = ThemeState(playback: playback, queue: queue)
        XCTAssertEqual(state.status, "playing")
        XCTAssertEqual(state.track, ThemeTrack(id: "A", title: "Song A", artist: "Artist", album: "Album", duration: 200))
        XCTAssertEqual(state.positionAt, 1_700_000_000_250)
        XCTAssertEqual(state.queue, ThemeQueue(title: "All songs", songIDs: ["A", "B"], index: 0))

        XCTAssertNil(ThemeState(playback: PlaybackState(status: .stopped), queue: nil).track)
    }

    func testMessageJSONHasKindVersionAndData() throws {
        let message = ThemeMessage.notice("No access")
        let object = try JSONSerialization.jsonObject(with: try message.json()) as? [String: Any]
        XCTAssertEqual(object?["kind"] as? String, "notice")
        XCTAssertEqual(object?["version"] as? Int, ThemeBridge.version)
        XCTAssertEqual(object?["data"] as? String, "No access")
    }

    func testLibraryAndSearchMessages() throws {
        let songs = [
            LibrarySong(id: "A", title: "Bohemian Rhapsody", artist: "Queen", album: "A Night at the Opera", year: 1975),
            LibrarySong(id: "B", title: "Video", artist: "Someone", album: "X", isMusic: false),
        ]
        let library = InMemorySongLibrary(songs: songs, playlists: [LibraryPlaylist(id: "P", name: "Mix", songIDs: ["A"])])
        let themeLibrary = ThemeLibrary(library)
        XCTAssertEqual(themeLibrary.songs.map(\.id), ["A"])
        XCTAssertEqual(themeLibrary.songs.first?.year, 1975)
        XCTAssertEqual(themeLibrary.playlists.first?.songIDs, ["A"])

        let results = ThemeSearchResults(text: "queen", results: LibrarySearch(library: library).search("queen"))
        XCTAssertEqual(results.songs.map(\.id), ["A"])
        XCTAssertEqual(results.artists.first?.name, "Queen")

        let object = try JSONSerialization.jsonObject(with: try ThemeMessage.library(themeLibrary).json()) as? [String: Any]
        XCTAssertEqual(object?["kind"] as? String, "library")
        XCTAssertNotNil((object?["data"] as? [String: Any])?["songs"])
    }

    func testJavaScriptCallsReceiveAndEscapesLineSeparators() throws {
        let script = try ThemeMessage.notice("one\u{2028}two").javaScript()
        XCTAssertTrue(script.hasPrefix("window.lunoamp && window.lunoamp.receive && window.lunoamp.receive({"))
        XCTAssertTrue(script.hasSuffix("});"))
        XCTAssertFalse(script.contains("\u{2028}"))
        XCTAssertTrue(script.contains("\\u2028"))
    }
}
