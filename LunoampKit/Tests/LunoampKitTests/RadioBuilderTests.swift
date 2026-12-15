import XCTest
@testable import LunoampKit

/// A small repeatable random source, so radio picks are the same every run.
private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

final class RadioBuilderTests: XCTestCase {
    private func song(_ id: String, _ artist: String, _ genre: String, _ year: Int = 2000) -> LibrarySong {
        LibrarySong(id: id, title: "Song \(id)", artist: artist, album: "", genre: genre, year: year)
    }

    private lazy var library = InMemorySongLibrary(songs: [
        song("seed", "Radiohead", "Alternative", 1997),
        song("r1", "Radiohead", "Alternative", 2000),
        song("r2", "Radiohead", "Alternative", 2003),
        song("r3", "Radiohead", "Alternative", 2007),
        song("a1", "Blur", "Alternative", 1997),
        song("a2", "Pulp", "Alternative", 1995),
        song("a3", "Suede", "Alternative", 1996),
        song("j1", "Miles Davis", "Jazz", 1959),
    ])

    func testPicksSameArtistOrGenreAndSkipsTheSeed() {
        var random = SeededRandom(state: 1)
        let picks = RadioBuilder.songs(
            seedID: "seed", seedTitle: "Song seed", seedArtist: "Radiohead",
            from: library, excluding: ["seed"], using: &random
        )
        let ids = Set(picks.map(\.id))
        XCTAssertEqual(ids, ["r1", "r2", "r3", "a1", "a2", "a3"])
        XCTAssertFalse(ids.contains("j1"))
    }

    func testNoArtistTwiceInARowWhileOthersAreLeft() {
        var random = SeededRandom(state: 7)
        let picks = RadioBuilder.songs(
            seedID: "seed", seedTitle: "Song seed", seedArtist: "Radiohead",
            from: library, excluding: ["seed"], using: &random
        )
        // Three other artists, so the first five picks can always alternate.
        for (a, b) in zip(picks.prefix(5), picks.prefix(5).dropFirst()) {
            XCTAssertNotEqual(a.artist, b.artist)
        }
    }

    func testRespectsExcludedSongsAndCount() {
        var random = SeededRandom(state: 3)
        let picks = RadioBuilder.songs(
            seedID: "seed", seedTitle: "Song seed", seedArtist: "Radiohead",
            from: library, excluding: ["seed", "a1"], count: 3, using: &random
        )
        XCTAssertEqual(picks.count, 3)
        XCTAssertFalse(picks.contains { $0.id == "a1" })
    }

    func testSeedNotInLibraryUsesTheArtistsGenres() {
        var random = SeededRandom(state: 5)
        let picks = RadioBuilder.songs(
            seedID: "streamed", seedTitle: "Streamed", seedArtist: "Miles Davis",
            from: library, excluding: [], using: &random
        )
        XCTAssertEqual(picks.map(\.id), ["j1"])
    }
}
