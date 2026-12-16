import XCTest
@testable import LunoampKit

final class PlaylistExportTests: XCTestCase {
    private let local = LibrarySong(id: "A", title: "Song A", artist: "Artist", album: "Album",
                                    genre: "Rock", year: 1999, durationMs: 215_500,
                                    location: "/Users/me/Music/Song A.m4a")
    private let streamed = LibrarySong(id: "B", title: "Song B", artist: "Other", album: "Album")
    private let playlist = LibraryPlaylist(id: "P1", name: "Road trip", songIDs: ["A", "B"])

    func testM3UListsFilesAndNotesSongsWithoutOne() throws {
        let export = try PlaylistExport.make(playlist, songs: [local, streamed], format: .m3u8)
        XCTAssertEqual(export.text, """
        #EXTM3U
        #PLAYLIST:Road trip
        #EXTINF:215,Artist - Song A
        /Users/me/Music/Song A.m4a
        # Not a file on this device (Apple Music or cloud only): Other - Song B

        """)
        XCTAssertEqual(export.songCount, 1)
        XCTAssertEqual(export.withoutFile, [streamed])
    }

    func testJSONKeepsEverySongAndReadsBack() throws {
        let export = try PlaylistExport.make(playlist, songs: [local, streamed], format: .json,
                                             exportedAt: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(export.songCount, 2)
        XCTAssertTrue(export.text.contains("\"location\" : \"/Users/me/Music/Song A.m4a\""))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(ExportedPlaylist.self, from: Data(export.text.utf8))
        XCTAssertEqual(file.format, "lunoamp-playlist")
        XCTAssertEqual(file.name, "Road trip")
        XCTAssertEqual(file.songs.map(\.id), ["A", "B"])
        XCTAssertEqual(file.songs[0].year, 1999)
        XCTAssertNil(file.songs[1].year)
        XCTAssertNil(file.songs[1].location)
        XCTAssertEqual(file.exportedAt, Date(timeIntervalSince1970: 0))
    }

    func testFileNames() {
        XCTAssertEqual(PlaylistExport.fileName(for: "Road trip", format: .m3u8), "Road trip.m3u8")
        XCTAssertEqual(PlaylistExport.fileName(for: "AC/DC: best", format: .json), "AC-DC- best.json")
        XCTAssertEqual(PlaylistExport.fileName(for: "..hidden", format: .m3u8), "hidden.m3u8")
        XCTAssertEqual(PlaylistExport.fileName(for: "  ", format: .m3u8), "playlist.m3u8")
    }
}
