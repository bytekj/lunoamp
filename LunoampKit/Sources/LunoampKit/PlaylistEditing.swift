import Foundation

/// Changes playlists in the player's library. The Mac changes the Music app's
/// playlists through AppleScript; an iPhone app could use MusicKit's library
/// requests. Positions count from 1, the way people number songs.
///
/// Only two song edits are needed: remove songs, and add songs at the end.
/// `setSongs(_:inPlaylist:)` builds every other edit (move, reorder) from them.
public protocol PlaylistEditor: AnyObject {
    /// The playlist's song IDs as the player has them right now, in order.
    func songIDs(inPlaylist id: String) throws -> [String]
    /// Makes a new, empty playlist and returns its ID.
    func createPlaylist(named name: String) throws -> String
    func renamePlaylist(id: String, to name: String) throws
    /// Deletes the playlist. Its songs stay in the library.
    func deletePlaylist(id: String) throws
    /// Adds songs at the end, in order.
    func appendSongs(_ songIDs: [String], toPlaylist id: String) throws
    /// Removes the songs at these positions (from 1), given in any order.
    func removeSongs(atPositions positions: [Int], fromPlaylist id: String) throws
}

extension PlaylistEditor {
    /// Makes the playlist hold exactly these songs, in this order, with the
    /// fewest removals and additions. Returns what it changed.
    @discardableResult
    public func setSongs(_ newSongIDs: [String], inPlaylist id: String) throws -> PlaylistChangePlan {
        let plan = PlaylistChangePlan(from: try songIDs(inPlaylist: id), to: newSongIDs)
        if !plan.removePositions.isEmpty {
            try removeSongs(atPositions: plan.removePositions, fromPlaylist: id)
        }
        if !plan.append.isEmpty {
            try appendSongs(plan.append, toPlaylist: id)
        }
        return plan
    }
}

public enum PlaylistEditError: Error, Equatable, CustomStringConvertible {
    /// Smart, Genius and folder playlists can't be changed.
    case notEditable(name: String, kind: String)
    case positionOutOfRange(Int, count: Int)
    case emptyName
    case playlistNotFound(String)
    case songNotFound(String)
    /// The player refused or failed, with its message.
    case player(String)

    public var description: String {
        switch self {
        case .notEditable(let name, let kind):
            return "\(name) is a \(kind) playlist, so its songs can't be changed here."
        case .positionOutOfRange(let position, let count):
            return count == 0
                ? "The playlist is empty, so there is no song \(position)."
                : "There is no song \(position); the playlist has songs 1 to \(count)."
        case .emptyName:
            return "A playlist needs a name."
        case .playlistNotFound(let text):
            return "No playlist matches \(text)."
        case .songNotFound(let id):
            return "No song with ID \(id) in the library."
        case .player(let message):
            return message
        }
    }
}

/// The fewest changes that turn one song list into another, using only the
/// two edits every player supports: remove songs, then add songs at the end.
///
/// It keeps the longest start of the new list that already appears in the
/// old list in the same order, removes everything else, and adds the rest.
/// So removing songs never re-adds anything, adding at the end never removes
/// anything, and a move only re-adds the songs after the moved one.
public struct PlaylistChangePlan: Equatable, Sendable {
    /// Positions to remove (from 1), highest first so lower ones stay valid.
    public let removePositions: [Int]
    /// Songs to add at the end afterwards, in order.
    public let append: [String]

    public init(from old: [String], to new: [String]) {
        var keep = Set<Int>()
        var searchFrom = 0
        var kept = 0
        for id in new {
            guard searchFrom < old.count, let found = old[searchFrom...].firstIndex(of: id) else { break }
            keep.insert(found)
            searchFrom = found + 1
            kept += 1
        }
        removePositions = old.indices.filter { !keep.contains($0) }.map { $0 + 1 }.reversed()
        append = Array(new[kept...])
    }

    public var isEmpty: Bool { removePositions.isEmpty && append.isEmpty }
}

/// Edits on a playlist's song list, as plain functions, so every app numbers
/// and checks positions the same way. Positions count from 1.
public enum PlaylistEdits {
    /// The list without the songs at these positions.
    public static func removing(positions: [Int], from ids: [String]) throws -> [String] {
        for position in positions where position < 1 || position > ids.count {
            throw PlaylistEditError.positionOutOfRange(position, count: ids.count)
        }
        let drop = Set(positions.map { $0 - 1 })
        return ids.enumerated().filter { !drop.contains($0.offset) }.map(\.element)
    }

    /// The list with the song at `from` moved so it ends up at position `to`.
    public static func moving(from: Int, to: Int, in ids: [String]) throws -> [String] {
        for position in [from, to] where !ids.indices.contains(position - 1) {
            throw PlaylistEditError.positionOutOfRange(position, count: ids.count)
        }
        var result = ids
        let id = result.remove(at: from - 1)
        result.insert(id, at: to - 1)
        return result
    }

    /// The list with songs added at the end. Unless duplicates are allowed,
    /// songs already in the list (or given twice) are skipped and returned.
    public static func adding(
        _ newIDs: [String], to ids: [String], allowDuplicates: Bool = false
    ) -> (ids: [String], skipped: [String]) {
        guard !allowDuplicates else { return (ids + newIDs, []) }
        var seen = Set(ids)
        var result = ids
        var skipped: [String] = []
        for id in newIDs {
            if seen.insert(id).inserted {
                result.append(id)
            } else {
                skipped.append(id)
            }
        }
        return (result, skipped)
    }
}

/// Playlists held in memory: for tests and previews without a real player.
public final class InMemoryPlaylistEditor: PlaylistEditor {
    public private(set) var playlists: [String: LibraryPlaylist]
    /// Every change made, in order, e.g. "remove P1 3,1" or "append P1 A,B".
    public private(set) var log: [String] = []
    private var nextNumber = 1

    public init(playlists: [LibraryPlaylist] = []) {
        self.playlists = Dictionary(playlists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func songIDs(inPlaylist id: String) throws -> [String] {
        try playlist(id).songIDs
    }

    public func createPlaylist(named name: String) throws -> String {
        guard !name.allSatisfy(\.isWhitespace) else { throw PlaylistEditError.emptyName }
        let id = "NEW\(nextNumber)"
        nextNumber += 1
        playlists[id] = LibraryPlaylist(id: id, name: name, songIDs: [])
        log.append("create \(id) \(name)")
        return id
    }

    public func renamePlaylist(id: String, to name: String) throws {
        guard !name.allSatisfy(\.isWhitespace) else { throw PlaylistEditError.emptyName }
        playlists[id] = try playlist(id).with(name: name)
        log.append("rename \(id) \(name)")
    }

    public func deletePlaylist(id: String) throws {
        _ = try playlist(id)
        playlists[id] = nil
        log.append("delete \(id)")
    }

    public func appendSongs(_ songIDs: [String], toPlaylist id: String) throws {
        let list = try editable(id)
        playlists[id] = list.with(songIDs: list.songIDs + songIDs)
        log.append("append \(id) \(songIDs.joined(separator: ","))")
    }

    public func removeSongs(atPositions positions: [Int], fromPlaylist id: String) throws {
        let list = try editable(id)
        playlists[id] = list.with(songIDs: try PlaylistEdits.removing(positions: positions, from: list.songIDs))
        log.append("remove \(id) \(positions.map(String.init).joined(separator: ","))")
    }

    private func playlist(_ id: String) throws -> LibraryPlaylist {
        guard let list = playlists[id] else { throw PlaylistEditError.playlistNotFound(id) }
        return list
    }

    private func editable(_ id: String) throws -> LibraryPlaylist {
        let list = try playlist(id)
        guard list.isEditable else { throw PlaylistEditError.notEditable(name: list.name, kind: list.kind) }
        return list
    }
}

/// Finds a playlist from what the user typed: its ID, its exact name, or the
/// start of its name. Case and accents don't matter.
public enum PlaylistLookup {
    public enum Match: Equatable {
        case found(LibraryPlaylist)
        case notFound
        /// Several playlists fit; the user should type more of the name.
        case ambiguous([LibraryPlaylist])
    }

    public static func find(_ text: String, in playlists: [LibraryPlaylist]) -> Match {
        let wanted = text.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return .notFound }
        if let byID = playlists.first(where: { $0.id.caseInsensitiveCompare(wanted) == .orderedSame }) {
            return .found(byID)
        }
        let folded = SearchQuery.fold(wanted)
        let tests: [(String) -> Bool] = [{ $0 == folded }, { $0.hasPrefix(folded) }]
        for test in tests {
            let hits = playlists.filter { test(SearchQuery.fold($0.name)) }
            if hits.count == 1 { return .found(hits[0]) }
            if hits.count > 1 { return .ambiguous(hits) }
        }
        return .notFound
    }
}
