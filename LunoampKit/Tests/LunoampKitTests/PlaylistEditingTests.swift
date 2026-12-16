import XCTest
@testable import LunoampKit

final class PlaylistChangePlanTests: XCTestCase {
    func testAddingAtTheEndOnlyAppends() {
        let plan = PlaylistChangePlan(from: ["A", "B"], to: ["A", "B", "C", "D"])
        XCTAssertEqual(plan.removePositions, [])
        XCTAssertEqual(plan.append, ["C", "D"])
    }

    func testRemovingOnlyRemovesHighestFirst() {
        let plan = PlaylistChangePlan(from: ["A", "B", "C", "D"], to: ["B", "D"])
        XCTAssertEqual(plan.removePositions, [3, 1])
        XCTAssertEqual(plan.append, [])
    }

    func testMovingReaddsOnlyTheSongsAfterIt() {
        // Move D to the front: keep D, re-add A, B, C after it.
        let plan = PlaylistChangePlan(from: ["A", "B", "C", "D"], to: ["D", "A", "B", "C"])
        XCTAssertEqual(plan.removePositions, [3, 2, 1])
        XCTAssertEqual(plan.append, ["A", "B", "C"])
        // Move A to the end: just one removal and one addition.
        let toEnd = PlaylistChangePlan(from: ["A", "B", "C"], to: ["B", "C", "A"])
        XCTAssertEqual(toEnd.removePositions, [1])
        XCTAssertEqual(toEnd.append, ["A"])
    }

    func testNoChange() {
        XCTAssertTrue(PlaylistChangePlan(from: ["A", "B"], to: ["A", "B"]).isEmpty)
    }

    func testDuplicatesKeepTheRightCopy() {
        let plan = PlaylistChangePlan(from: ["A", "B", "A", "C"], to: ["A", "C"])
        XCTAssertEqual(plan.removePositions, [3, 2])
        XCTAssertEqual(plan.append, [])
    }

    func testEveryPlanGivesTheWantedList() throws {
        let cases: [([String], [String])] = [
            ([], ["A"]), (["A"], []), (["A", "B", "C"], ["C", "B", "A"]),
            (["A", "A", "B"], ["B", "A", "A"]), (["X", "Y"], ["A", "B"]),
        ]
        for (old, new) in cases {
            let editor = InMemoryPlaylistEditor(playlists: [LibraryPlaylist(id: "P", name: "Mix", songIDs: old)])
            try editor.setSongs(new, inPlaylist: "P")
            XCTAssertEqual(try editor.songIDs(inPlaylist: "P"), new, "from \(old)")
        }
    }
}

final class PlaylistEditsTests: XCTestCase {
    func testRemoving() throws {
        XCTAssertEqual(try PlaylistEdits.removing(positions: [1, 3], from: ["A", "B", "C"]), ["B"])
        XCTAssertThrowsError(try PlaylistEdits.removing(positions: [4], from: ["A", "B", "C"])) { error in
            XCTAssertEqual(error as? PlaylistEditError, .positionOutOfRange(4, count: 3))
        }
        XCTAssertThrowsError(try PlaylistEdits.removing(positions: [0], from: ["A"]))
    }

    func testMoving() throws {
        XCTAssertEqual(try PlaylistEdits.moving(from: 3, to: 1, in: ["A", "B", "C"]), ["C", "A", "B"])
        XCTAssertEqual(try PlaylistEdits.moving(from: 1, to: 3, in: ["A", "B", "C"]), ["B", "C", "A"])
        XCTAssertThrowsError(try PlaylistEdits.moving(from: 1, to: 4, in: ["A", "B", "C"]))
    }

    func testAddingSkipsDuplicatesUnlessAllowed() {
        let skipped = PlaylistEdits.adding(["B", "C", "C"], to: ["A", "B"])
        XCTAssertEqual(skipped.ids, ["A", "B", "C"])
        XCTAssertEqual(skipped.skipped, ["B", "C"])
        XCTAssertEqual(PlaylistEdits.adding(["B"], to: ["A", "B"], allowDuplicates: true).ids, ["A", "B", "B"])
    }
}

final class InMemoryPlaylistEditorTests: XCTestCase {
    func testCreateRenameDelete() throws {
        let editor = InMemoryPlaylistEditor()
        let id = try editor.createPlaylist(named: "New")
        try editor.appendSongs(["A"], toPlaylist: id)
        try editor.renamePlaylist(id: id, to: "Renamed")
        XCTAssertEqual(editor.playlists[id]?.name, "Renamed")
        XCTAssertEqual(try editor.songIDs(inPlaylist: id), ["A"])
        try editor.deletePlaylist(id: id)
        XCTAssertNil(editor.playlists[id])
        XCTAssertThrowsError(try editor.createPlaylist(named: "  "))
    }

    func testSmartPlaylistsCannotBeChanged() {
        let editor = InMemoryPlaylistEditor(playlists: [LibraryPlaylist(id: "S", name: "Top 25", kind: "smart", songIDs: [])])
        XCTAssertThrowsError(try editor.appendSongs(["A"], toPlaylist: "S")) { error in
            XCTAssertEqual(error as? PlaylistEditError, .notEditable(name: "Top 25", kind: "smart"))
        }
    }

    func testSetSongsUsesTheSmallestChange() throws {
        let editor = InMemoryPlaylistEditor(playlists: [LibraryPlaylist(id: "P", name: "Mix", songIDs: ["A", "B", "C"])])
        try editor.setSongs(["A", "C", "D"], inPlaylist: "P")
        XCTAssertEqual(editor.log, ["remove P 2", "append P D"])
    }
}

final class PlaylistLookupTests: XCTestCase {
    private let playlists = [
        LibraryPlaylist(id: "00AB", name: "Road trip", songIDs: []),
        LibraryPlaylist(id: "00CD", name: "Road trip 2", songIDs: []),
        LibraryPlaylist(id: "00EF", name: "Café mornings", songIDs: []),
    ]

    func testExactNameWinsOverLongerNames() {
        XCTAssertEqual(PlaylistLookup.find("road TRIP", in: playlists), .found(playlists[0]))
    }

    func testStartOfNameAndAccents() {
        XCTAssertEqual(PlaylistLookup.find("cafe", in: playlists), .found(playlists[2]))
    }

    func testIDAndAmbiguousAndMissing() {
        XCTAssertEqual(PlaylistLookup.find("00cd", in: playlists), .found(playlists[1]))
        XCTAssertEqual(PlaylistLookup.find("road", in: playlists), .ambiguous([playlists[0], playlists[1]]))
        XCTAssertEqual(PlaylistLookup.find("jazz", in: playlists), .notFound)
        XCTAssertEqual(PlaylistLookup.find(" ", in: playlists), .notFound)
    }
}
