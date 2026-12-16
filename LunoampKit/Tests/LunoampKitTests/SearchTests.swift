import XCTest
@testable import LunoampKit

final class SearchQueryTests: XCTestCase {
    func testWordsAreFoldedAndSplit() {
        let query = SearchQuery("  Beyoncé   HALO ")
        XCTAssertEqual(query.terms, ["beyonce", "halo"])
        XCTAssertFalse(query.hasFilters)
    }

    func testQuotesKeepAPhrase() {
        XCTAssertEqual(SearchQuery("\"night at the\" opera").terms, ["night at the", "opera"])
        XCTAssertEqual(SearchQuery("\u{201C}night at the\u{201D}").terms, ["night at the"])
    }

    func testFieldFiltersAndYear() {
        let query = SearchQuery("artist:\"Pink Floyd\" year:1973 money")
        XCTAssertEqual(query.filters[.artist], ["pink floyd"])
        XCTAssertEqual(query.year, 1973)
        XCTAssertEqual(query.terms, ["money"])
        XCTAssertTrue(query.hasFilters)
    }

    func testUnknownPrefixesAndQuotedColonsAreJustWords() {
        XCTAssertEqual(SearchQuery("re:birth").terms, ["re:birth"])
        XCTAssertEqual(SearchQuery("\"artist: x\"").terms, ["artist: x"])
        XCTAssertEqual(SearchQuery("year:soon").terms, ["year:soon"])
    }

    func testEmptyFiltersAreIgnoredWhileTyping() {
        XCTAssertTrue(SearchQuery("artist:").isEmpty)
        XCTAssertTrue(SearchQuery("   ").isEmpty)
    }

    func testCommandLineWordsKeepFilterValuesTogether() {
        // What the shell passes for: lunoamp search artist:"pink floyd" "dark side"
        let query = SearchQuery(arguments: ["artist:pink floyd", "dark side"])
        XCTAssertEqual(query.filters[.artist], ["pink floyd"])
        XCTAssertEqual(query.terms, ["dark", "side"])
        XCTAssertEqual(SearchQuery(arguments: ["re: birth"]).terms, ["re:", "birth"])
    }

    func testFilterTextQuotesWhenNeeded() {
        XCTAssertEqual(SearchQuery.filter(.artist, "Pink Floyd"), "artist:\"Pink Floyd\"")
        XCTAssertEqual(SearchQuery.filter(.album, "Blur"), "album:Blur")
        XCTAssertEqual(SearchQuery(SearchQuery.filter(.artist, "Pink Floyd")).filters[.artist], ["pink floyd"])
    }
}

final class LibrarySearchTests: XCTestCase {
    private func song(_ id: String, _ title: String, _ artist: String, _ album: String,
                      genre: String = "Rock", year: Int = 0) -> LibrarySong {
        LibrarySong(id: id, title: title, artist: artist, album: album, genre: genre, year: year)
    }

    private lazy var library = InMemorySongLibrary(
        songs: [
            song("1", "Bohemian Rhapsody", "Queen", "A Night at the Opera", year: 1975),
            song("2", "Love of My Life", "Queen", "A Night at the Opera", year: 1975),
            song("3", "Radio Ga Ga", "Queen", "The Works", year: 1984),
            song("4", "Halo", "Beyoncé", "I Am... Sasha Fierce", genre: "Pop", year: 2008),
            song("5", "Money", "Pink Floyd", "The Dark Side of the Moon", year: 1973),
            song("6", "Opera Song", "Somebody", "Arias", genre: "Classical"),
            LibrarySong(id: "7", title: "Queen podcast", artist: "Host", album: "Show", isMusic: false),
        ],
        playlists: [
            LibraryPlaylist(id: "P1", name: "Queen favourites", songIDs: ["1", "3"]),
            LibraryPlaylist(id: "P2", name: "Road trip", songIDs: ["4"]),
        ]
    )

    private lazy var search = LibrarySearch(library: library)

    func testAllWordsMustMatchAcrossFields() {
        let results = search.search("queen opera")
        XCTAssertEqual(results.songs.map(\.id), ["1", "2"])
        XCTAssertEqual(results.songMatches, 2)
    }

    func testAccentsAndCaseDoNotMatter() {
        XCTAssertEqual(search.search("BEYONCE").songs.map(\.id), ["4"])
    }

    func testTitleMatchesRankFirst() {
        // "opera" is the start of song 6's title, but only the album of songs 1 and 2.
        XCTAssertEqual(search.search("opera").songs.map(\.id), ["6", "1", "2"])
    }

    func testYearIsSearchableAsAWordAndAFilter() {
        XCTAssertEqual(search.search("1984").songs.map(\.id), ["3"])
        XCTAssertEqual(search.search("artist:queen year:1975").songs.map(\.id), ["1", "2"])
    }

    func testFieldFilterLooksOnlyInThatField() {
        XCTAssertEqual(search.search("title:opera").songs.map(\.id), ["6"])
        XCTAssertEqual(search.search("genre:pop").songs.map(\.id), ["4"])
    }

    func testPhraseDoesNotRunAcrossFields() {
        // "Rhapsody" ends the title and "Queen" is the artist.
        XCTAssertTrue(search.search("\"rhapsody queen\"").songs.isEmpty)
    }

    func testNonMusicIsNotSearched() {
        XCTAssertFalse(search.search("podcast").songs.contains { $0.id == "7" })
    }

    func testArtistsAlbumsAndPlaylists() {
        let results = search.search("queen")
        XCTAssertEqual(results.artists, [SearchResults.Artist(name: "Queen", songCount: 3)])
        XCTAssertEqual(results.albums.first, SearchResults.Album(title: "A Night at the Opera", artist: "Queen", songCount: 2))
        XCTAssertEqual(results.albums.count, 2)
        XCTAssertEqual(results.playlists.map(\.id), ["P1"])
    }

    func testFiltersAskForSongsOnly() {
        let results = search.search("artist:queen")
        XCTAssertEqual(results.songMatches, 3)
        XCTAssertTrue(results.artists.isEmpty)
        XCTAssertTrue(results.playlists.isEmpty)
    }

    func testLimitKeepsTheCount() {
        let results = search.search("queen", limit: 1)
        XCTAssertEqual(results.songs.count, 1)
        XCTAssertEqual(results.songMatches, 3)
    }

    func testEmptyQueryFindsNothing() {
        XCTAssertTrue(search.search("").isEmpty)
    }
}
