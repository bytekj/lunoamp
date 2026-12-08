import ArgumentParser

@main
struct Lunoamp: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "lunoamp",
        abstract: "A command line music player for macOS.",
        version: "0.1.0",
        subcommands: [Library.self]
    )
}

struct Library: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Look at your Music app library.",
        subcommands: [LibraryReportCommand.self],
        defaultSubcommand: LibraryReportCommand.self
    )
}

struct LibraryReportCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "report",
        abstract: "Summarise songs, albums, artists, genres and playlists."
    )

    @Option(name: .shortAndLong, help: "How many entries to show in each top list.")
    var top: Int = 10

    @Flag(help: "Include videos, podcasts and audiobooks, not just music.")
    var allMedia = false

    @Flag(help: "Skip the per-playlist table.")
    var noPlaylists = false

    @Flag(help: "Print the report as JSON instead of text.")
    var json = false

    mutating func validate() throws {
        guard top > 0 else { throw ValidationError("--top must be at least 1.") }
    }

    func run() throws {
        let report = try LibraryReport.load(top: top, includeAllMedia: allMedia)
        if json {
            print(try report.jsonString())
        } else {
            print(report.text(showPlaylists: !noPlaylists))
        }
    }
}
