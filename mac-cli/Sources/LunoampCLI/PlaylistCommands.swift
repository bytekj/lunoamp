import ArgumentParser
import Foundation
import LunoampKit

extension PlaylistExportFormat: ExpressibleByArgument {}

struct PlaylistCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "playlist",
        abstract: "List, show, create, change and export your playlists.",
        discussion: """
        A playlist can be named by its full name, the start of its name, or its
        ID from `lunoamp playlist list --ids`. Song numbers are the ones
        `lunoamp playlist show` prints. Changes happen in the Music app straight
        away; removing songs from a playlist leaves them in your library.
        """,
        subcommands: [List.self, Show.self, Create.self, Add.self, Remove.self,
                      Move.self, Rename.self, Delete.self, Export.self],
        defaultSubcommand: List.self
    )
}

// MARK: - Choosing songs

/// Which songs to put in a playlist: words to search for, song IDs, or both.
struct SongChoice: ParsableArguments {
    @Argument(help: "Words to find the songs, as in `lunoamp search`.")
    var words: [String] = []

    @Option(name: .customLong("song"), help: "A song ID from `lunoamp search` (can be given more than once).")
    var songIDs: [String] = []

    @Flag(help: "Use every song the search finds, in library order.")
    var all = false

    @Option(help: "Use these search results by number, e.g. --pick 2 or --pick 1,3,5-7.")
    var pick: String?

    @Flag(help: "Add songs even when they are already in the playlist.")
    var allowDuplicates = false

    var isEmpty: Bool { words.isEmpty && songIDs.isEmpty }

    func songs(in store: LibraryStore) throws -> [LibrarySong] {
        var chosen: [LibrarySong] = []
        for id in songIDs {
            guard let song = store.songsByID[id.uppercased()] else { throw PlaylistEditError.songNotFound(id) }
            chosen.append(song)
        }
        guard !words.isEmpty else {
            if all || pick != nil { throw CLIError("--all and --pick need words to search for.") }
            return chosen
        }

        let query = SearchQuery(arguments: words)
        let found = LibrarySearch(library: store).search(query, limit: Int.max).songs
        guard !found.isEmpty else { throw CLIError("No songs in your library match \(query.text).") }

        if let pick {
            let numbers = try Self.numbers(pick)
            for number in numbers where !found.indices.contains(number - 1) {
                throw CLIError("There is no result \(number): the search found \(found.count) songs.")
            }
            return chosen + numbers.map { found[$0 - 1] }
        }
        if all {
            let order = Dictionary(store.songs.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
            return chosen + found.sorted { (order[$0.id] ?? Int.max) < (order[$1.id] ?? Int.max) }
        }
        if found.count == 1 { return chosen + found }

        let shown = Array(found.prefix(20))
        var message = "\(found.count) songs match \(query.text). Add --pick with the numbers you want "
            + "(e.g. --pick 1,3), or --all for every one:\n\n"
            + SearchOutput.songTable(shown)
        if found.count > shown.count {
            message += "\n\n(and \(found.count - shown.count) more; add words to narrow the search)"
        }
        throw CLIError(message)
    }

    /// "1,3,5-7" → [1, 3, 5, 6, 7].
    static func numbers(_ text: String) throws -> [Int] {
        var numbers: [Int] = []
        for part in text.split(separator: ",") {
            let ends = part.split(separator: "-").map { Int($0.trimmingCharacters(in: .whitespaces)) }
            switch ends.count {
            case 1:
                guard let n = ends[0] else { throw CLIError("--pick takes numbers like 2 or 1,3,5-7.") }
                numbers.append(n)
            case 2:
                guard let a = ends[0], let b = ends[1], a <= b else {
                    throw CLIError("--pick takes numbers like 2 or 1,3,5-7.")
                }
                numbers += Array(a...b)
            default:
                throw CLIError("--pick takes numbers like 2 or 1,3,5-7.")
            }
        }
        guard !numbers.isEmpty else { throw CLIError("--pick takes numbers like 2 or 1,3,5-7.") }
        return numbers
    }
}

// MARK: - Shared helpers

enum PlaylistCLI {
    /// The playlist the user named, among the playlists they see in Music.
    static func find(_ text: String, in store: LibraryStore, editable: Bool) throws -> LibraryPlaylist {
        switch PlaylistLookup.find(text, in: store.playlists) {
        case .found(let playlist):
            if editable, !playlist.isEditable {
                throw PlaylistEditError.notEditable(name: playlist.name, kind: playlist.kind)
            }
            return playlist
        case .notFound:
            throw CLIError("No playlist matches \"\(text)\". Run `lunoamp playlist list` to see them. "
                + "A playlist made a moment ago can take a few seconds to show up.")
        case .ambiguous(let hits):
            let names = hits.prefix(8).map { "\"\($0.name)\"" }.joined(separator: ", ")
            throw CLIError("Several playlists match \"\(text)\": \(names). Type more of the name, "
                + "or use the ID from `lunoamp playlist list --ids`.")
        }
    }

    /// Reads the playlist back from Music and warns when it isn't what lunoamp expected.
    static func check(_ editor: MusicPlaylistEditor, playlistID: String, name: String, expected: [String]) {
        guard let actual = try? editor.songIDs(inPlaylist: playlistID), actual != expected else { return }
        printWarning("Note: Music now shows \(actual.count) songs in \(name), not the \(expected.count) "
            + "lunoamp expected. Check the playlist in the Music app.")
    }

    static func songCount(_ n: Int) -> String { n == 1 ? "1 song" : "\(n) songs" }

    static func songName(_ id: String, in store: LibraryStore) -> String {
        guard let song = store.songsByID[id] else { return "song \(id)" }
        return "\(song.title) — \(song.artist)"
    }
}

// MARK: - Commands

extension PlaylistCommand {
    struct List: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "List your playlists.")

        @Flag(help: "Show each playlist's ID.")
        var ids = false

        func run() throws {
            let store = try LibraryStore()
            guard !store.playlists.isEmpty else {
                print("You have no playlists yet. Make one with: lunoamp playlist create \"Name\"")
                return
            }
            for playlist in store.playlists {
                let kind = playlist.kind == "playlist" ? "" : "  [\(playlist.kind), can't edit songs]"
                let id = ids ? "  " + playlist.id : ""
                print(Text.fit(playlist.name + kind, 56) + Text.right(PlaylistCLI.songCount(playlist.songIDs.count), 12) + id)
            }
        }
    }

    struct Show: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Show a playlist's songs, numbered.")

        @Argument(help: "The playlist's name, the start of it, or its ID.")
        var playlist: String

        func run() throws {
            let store = try LibraryStore()
            let found = try PlaylistCLI.find(playlist, in: store, editable: false)
            // Music has the latest order when it is open; the library file can lag a few seconds.
            var ids = found.songIDs
            if found.isEditable, MusicPlaylistEditor.isMusicRunning(),
               let live = try? MusicPlaylistEditor().songIDs(inPlaylist: found.id) {
                ids = live
            }
            print("\(found.name) · \(PlaylistCLI.songCount(ids.count))")
            guard !ids.isEmpty else { return }
            let songs = ids.map { id in
                store.songsByID[id] ?? LibrarySong(id: id, title: "(not in the library snapshot)", artist: "", album: "")
            }
            print(SearchOutput.songTable(songs))
        }
    }

    struct Create: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Make a new playlist, empty or with songs.",
            discussion: """
            Examples:
              lunoamp playlist create "Road trip"
              lunoamp playlist create "Queen live" artist:queen live --all
              lunoamp playlist create "Mix" --song 1A2B3C4D5E6F7081 --song 0F1E2D3C4B5A6978
            """
        )

        @Argument(help: "The new playlist's name.")
        var name: String

        @OptionGroup var choice: SongChoice

        @Flag(help: "Make it even if a playlist with this name already exists.")
        var force = false

        func run() throws {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { throw PlaylistEditError.emptyName }
            let store = try LibraryStore()
            if !force, store.playlists.contains(where: { SearchQuery.fold($0.name) == SearchQuery.fold(clean) }) {
                throw CLIError("You already have a playlist called \"\(clean)\". Pick another name, or add --force to make a second one.")
            }
            // Pick the songs first, so a search that needs --pick makes no empty playlist.
            let songs = try choice.songs(in: store)
            let ids = PlaylistEdits.adding(songs.map(\.id), to: [], allowDuplicates: choice.allowDuplicates).ids

            let editor = MusicPlaylistEditor()
            let id = try editor.createPlaylist(named: clean)
            try editor.appendSongs(ids, toPlaylist: id)
            PlaylistCLI.check(editor, playlistID: id, name: clean, expected: ids)
            print("Made playlist \"\(clean)\" with \(PlaylistCLI.songCount(ids.count)).")
        }
    }

    struct Add: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Add songs to the end of a playlist.",
            discussion: """
            Examples:
              lunoamp playlist add "Road trip" bohemian rhapsody
              lunoamp playlist add "Road trip" artist:queen --pick 1,4
              lunoamp playlist add "Road trip" album:"a night at the opera" --all
            Songs already in the playlist are skipped unless you add --allow-duplicates.
            """
        )

        @Argument(help: "The playlist's name, the start of it, or its ID.")
        var playlist: String

        @OptionGroup var choice: SongChoice

        func run() throws {
            guard !choice.isEmpty else {
                throw CLIError("Say which songs to add: words to search for, or --song with an ID from `lunoamp search`.")
            }
            let store = try LibraryStore()
            let target = try PlaylistCLI.find(playlist, in: store, editable: true)
            let songs = try choice.songs(in: store)

            let editor = MusicPlaylistEditor()
            let current = try editor.songIDs(inPlaylist: target.id)
            let result = PlaylistEdits.adding(songs.map(\.id), to: current, allowDuplicates: choice.allowDuplicates)
            let added = result.ids.count - current.count
            if added > 0 {
                try editor.setSongs(result.ids, inPlaylist: target.id)
                PlaylistCLI.check(editor, playlistID: target.id, name: target.name, expected: result.ids)
                print("Added \(PlaylistCLI.songCount(added)) to \(target.name), which now has \(PlaylistCLI.songCount(result.ids.count)).")
            } else {
                print("Nothing added to \(target.name).")
            }
            if !result.skipped.isEmpty {
                print("Skipped \(PlaylistCLI.songCount(result.skipped.count)) already in it (use --allow-duplicates to add them again).")
            }
        }
    }

    struct Remove: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Remove songs from a playlist by number. They stay in your library.",
            discussion: "Numbers are the ones `lunoamp playlist show` prints, e.g. lunoamp playlist remove \"Road trip\" 3 7"
        )

        @Argument(help: "The playlist's name, the start of it, or its ID.")
        var playlist: String

        @Argument(help: "Song numbers to remove.")
        var positions: [Int]

        func run() throws {
            let store = try LibraryStore()
            let target = try PlaylistCLI.find(playlist, in: store, editable: true)
            let editor = MusicPlaylistEditor()
            let current = try editor.songIDs(inPlaylist: target.id)
            let remaining = try PlaylistEdits.removing(positions: positions, from: current)
            try editor.setSongs(remaining, inPlaylist: target.id)
            PlaylistCLI.check(editor, playlistID: target.id, name: target.name, expected: remaining)
            for position in Set(positions).sorted() {
                print("Removed \(position). \(PlaylistCLI.songName(current[position - 1], in: store))")
            }
            print("\(target.name) now has \(PlaylistCLI.songCount(remaining.count)).")
        }
    }

    struct Move: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Move a song to another place in a playlist.",
            discussion: """
            lunoamp playlist move "Road trip" 7 1   moves song 7 to the top.
            Music can't reorder songs by script, so lunoamp takes out the songs
            from the new place onwards and adds them back in the new order.
            """
        )

        @Argument(help: "The playlist's name, the start of it, or its ID.")
        var playlist: String

        @Argument(help: "The song's number now.")
        var from: Int

        @Argument(help: "The number it should have.")
        var to: Int

        func run() throws {
            let store = try LibraryStore()
            let target = try PlaylistCLI.find(playlist, in: store, editable: true)
            let editor = MusicPlaylistEditor()
            let current = try editor.songIDs(inPlaylist: target.id)
            let moved = try PlaylistEdits.moving(from: from, to: to, in: current)
            guard moved != current else {
                print("Song \(from) is already there.")
                return
            }
            try editor.setSongs(moved, inPlaylist: target.id)
            PlaylistCLI.check(editor, playlistID: target.id, name: target.name, expected: moved)
            print("Moved \(PlaylistCLI.songName(current[from - 1], in: store)) from \(from) to \(to) in \(target.name).")
        }
    }

    struct Rename: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Rename a playlist.")

        @Argument(help: "The playlist's name, the start of it, or its ID.")
        var playlist: String

        @Argument(help: "The new name.")
        var newName: String

        func run() throws {
            let store = try LibraryStore()
            let target = try PlaylistCLI.find(playlist, in: store, editable: false)
            try MusicPlaylistEditor().renamePlaylist(id: target.id, to: newName)
            print("Renamed \(target.name) to \(newName.trimmingCharacters(in: .whitespacesAndNewlines)).")
        }
    }

    struct Delete: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Delete a playlist. Its songs stay in your library.",
            discussion: "It asks before deleting. Add --yes to skip the question, e.g. in scripts."
        )

        @Argument(help: "The playlist's name, the start of it, or its ID.")
        var playlist: String

        @Flag(name: .shortAndLong, help: "Delete without asking.")
        var yes = false

        func run() throws {
            let store = try LibraryStore()
            let target = try PlaylistCLI.find(playlist, in: store, editable: false)
            let summary = "\(target.name) (\(PlaylistCLI.songCount(target.songIDs.count)))"
            if !yes {
                guard isatty(STDIN_FILENO) == 1 else {
                    throw CLIError("Add --yes to delete \(summary) without being asked.")
                }
                print("Delete the playlist \(summary)? Its songs stay in your library. [y/N] ", terminator: "")
                fflush(stdout)
                let answer = readLine()?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
                guard answer == "y" || answer == "yes" else {
                    print("Kept \(target.name).")
                    return
                }
            }
            try MusicPlaylistEditor().deletePlaylist(id: target.id)
            print("Deleted the playlist \(target.name). Its songs are still in your library.")
        }
    }

    struct Export: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Save playlists as M3U or JSON files.",
            discussion: """
            M3U (.m3u8) lists the song files, for VLC, other players, or the Music app's
            File > Library > Import Playlist. Songs with no file on this Mac (streamed
            from Apple Music, or in the cloud only) can't go in an M3U file; they are
            listed as comments. JSON keeps every song's details, files or not.

            Examples:
              lunoamp playlist export "Road trip"                   # Road trip.m3u8 here
              lunoamp playlist export "Road trip" --format json -o -  # print the JSON
              lunoamp playlist export --all -o ~/Music/exports      # every playlist
            """
        )

        @Argument(help: "Playlists to export, by name, start of the name, or ID.")
        var playlists: [String] = []

        @Flag(help: "Export every playlist.")
        var all = false

        @Option(help: "m3u8 or json.")
        var format: PlaylistExportFormat = .m3u8

        @Option(name: .shortAndLong, help: "File to write, or a folder. - prints one playlist instead. With several playlists, a folder (default: lunoamp-playlists).")
        var output: String?

        mutating func validate() throws {
            if all, !playlists.isEmpty { throw ValidationError("Name playlists or use --all, not both.") }
            if !all, playlists.isEmpty { throw ValidationError("Name a playlist to export, or use --all.") }
            if output == "-", all || playlists.count > 1 { throw ValidationError("-o - prints one playlist only.") }
        }

        func run() throws {
            let store = try LibraryStore()
            let targets: [LibraryPlaylist] = try all
                ? store.playlists
                : playlists.map { try PlaylistCLI.find($0, in: store, editable: false) }
            guard !targets.isEmpty else {
                print("You have no playlists to export.")
                return
            }
            let fileManager = FileManager.default

            if targets.count == 1, !all {
                let playlist = targets[0]
                let export = try PlaylistExport.make(playlist, songs: store.songs(in: playlist), format: format, exportedAt: Date())
                if output == "-" {
                    print(export.text, terminator: "")
                    report(export, playlist: playlist, to: nil)
                    return
                }
                let fileName = PlaylistExport.fileName(for: playlist.name, format: format)
                var url = URL(fileURLWithPath: output ?? fileName)
                var isFolder: ObjCBool = false
                if fileManager.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue {
                    url.appendPathComponent(fileName)
                }
                try write(export, to: url)
                report(export, playlist: playlist, to: url)
                return
            }

            let folder = URL(fileURLWithPath: output ?? "lunoamp-playlists", isDirectory: true)
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            var used = Set<String>()
            for playlist in targets {
                // Two playlists can share a name; don't let one file replace the other.
                var fileName = PlaylistExport.fileName(for: playlist.name, format: format)
                var copy = 2
                while used.contains(fileName.lowercased()) {
                    fileName = PlaylistExport.fileName(for: "\(playlist.name) (\(copy))", format: format)
                    copy += 1
                }
                used.insert(fileName.lowercased())
                let export = try PlaylistExport.make(playlist, songs: store.songs(in: playlist), format: format, exportedAt: Date())
                let url = folder.appendingPathComponent(fileName)
                try write(export, to: url)
                report(export, playlist: playlist, to: url)
            }
            print("Exported \(targets.count) playlists to \(folder.path).")
        }

        private func write(_ export: PlaylistExport, to url: URL) throws {
            do {
                try export.text.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                throw CLIError("Couldn't write \(url.path): \(error.localizedDescription)")
            }
        }

        /// One line per playlist; warnings go to standard error so `-o -` output stays clean.
        private func report(_ export: PlaylistExport, playlist: LibraryPlaylist, to url: URL?) {
            if let url {
                print("Saved \(url.path): \(PlaylistCLI.songCount(export.songCount)).")
            }
            if !export.withoutFile.isEmpty {
                printWarning("  \(PlaylistCLI.songCount(export.withoutFile.count)) in \(playlist.name) have no file on this Mac "
                    + "(Apple Music or cloud only), so the M3U lists them as comments. Use --format json to keep them.")
            }
        }
    }
}
