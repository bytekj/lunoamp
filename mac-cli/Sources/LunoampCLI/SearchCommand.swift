import ArgumentParser
import Foundation
import LunoampKit

/// An error that ends a command with a plain message and no usage text.
struct CLIError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Prints to standard error, for warnings that shouldn't end up in a file.
func printWarning(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

struct SearchCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "search",
        abstract: "Search your library for songs, artists, albums and playlists.",
        discussion: """
        Every word must appear in the song's title, artist, album, genre or year,
        in any order. Case and accents don't matter. To look in one field, use
        title:, artist:, album:, genre: or year:, for example:

          lunoamp search queen opera
          lunoamp search artist:"pink floyd" year:1973

        The ID column is what `lunoamp playlist add --song` takes.
        """
    )

    @Argument(help: "What to search for.")
    var words: [String]

    @Option(name: .shortAndLong, help: "Most songs to show.")
    var limit: Int = 50

    @Flag(help: "Print the results as JSON.")
    var json = false

    mutating func validate() throws {
        guard limit > 0 else { throw ValidationError("--limit must be at least 1.") }
    }

    func run() throws {
        let query = SearchQuery(arguments: words)
        guard !query.isEmpty else { throw ValidationError("Type something to search for.") }
        let store = try LibraryStore()
        let results = LibrarySearch(library: store).search(query, limit: limit)
        if json {
            print(try SearchOutput.json(query: query, results: results))
        } else {
            print(SearchOutput.text(query: query, results: results))
        }
    }
}

enum SearchOutput {
    static func text(query: SearchQuery, results: SearchResults) -> String {
        guard !results.isEmpty else { return "Nothing in your library matches \(query.text)." }
        var lines: [String] = []
        if !results.playlists.isEmpty {
            lines.append("Playlists")
            for playlist in results.playlists {
                lines.append("  " + Text.fit(playlist.name, 50) + Text.right("\(playlist.songIDs.count) songs", 12))
            }
            lines.append("")
        }
        if !results.artists.isEmpty {
            lines.append("Artists")
            for artist in results.artists {
                lines.append("  " + Text.fit(artist.name, 50) + Text.right("\(artist.songCount) songs", 12))
            }
            lines.append("")
        }
        if !results.albums.isEmpty {
            lines.append("Albums")
            for album in results.albums {
                lines.append("  " + Text.fit("\(album.title) — \(album.artist)", 50) + Text.right("\(album.songCount) songs", 12))
            }
            lines.append("")
        }
        if !results.songs.isEmpty {
            lines.append("Songs")
            lines.append(songTable(results.songs))
            if results.songMatches > results.songs.count {
                lines.append("")
                lines.append("Showing \(results.songs.count) of \(results.songMatches) songs. Use --limit to see more, or add words to narrow it.")
            }
        } else if results.songMatches == 0 {
            lines.append("No songs match.")
        }
        return lines.joined(separator: "\n")
    }

    /// Numbered rows: number, title, artist, album, time and ID.
    static func songTable(_ songs: [LibrarySong], numbers: [Int]? = nil) -> String {
        var lines = ["  " + Text.right("#", 4) + "  " + Text.fit("Title", 32) + " " + Text.fit("Artist", 22) + " "
            + Text.fit("Album", 24) + Text.right("Time", 7) + "  ID"]
        for (index, song) in songs.enumerated() {
            let number = numbers?[index] ?? index + 1
            lines.append("  " + Text.right("\(number)", 4) + "  " + Text.fit(song.title, 32) + " "
                + Text.fit(song.artist, 22) + " " + Text.fit(song.album, 24)
                + Text.right(Text.time(Double(song.durationMs) / 1000), 7) + "  " + song.id)
        }
        return lines.joined(separator: "\n")
    }

    private struct JSONResults: Encodable {
        struct Artist: Encodable { var name: String; var songs: Int }
        struct Album: Encodable { var title: String; var artist: String; var songs: Int }
        struct Playlist: Encodable { var id: String; var name: String; var kind: String; var songs: Int }
        var query: String
        var songMatches: Int
        var songs: [ExportedPlaylist.Song]
        var artists: [Artist]
        var albums: [Album]
        var playlists: [Playlist]
    }

    static func json(query: SearchQuery, results: SearchResults) throws -> String {
        let output = JSONResults(
            query: query.text,
            songMatches: results.songMatches,
            songs: results.songs.map(ExportedPlaylist.Song.init),
            artists: results.artists.map { .init(name: $0.name, songs: $0.songCount) },
            albums: results.albums.map { .init(title: $0.title, artist: $0.artist, songs: $0.songCount) },
            playlists: results.playlists.map { .init(id: $0.id, name: $0.name, kind: $0.kind, songs: $0.songIDs.count) }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(output), as: UTF8.self)
    }
}
