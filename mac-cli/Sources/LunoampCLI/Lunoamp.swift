import ArgumentParser

@main
struct Lunoamp: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "lunoamp",
        abstract: "A command line music player for macOS.",
        version: "0.2.0",
        subcommands: [Player.self, Library.self],
        defaultSubcommand: Player.self
    )
}

struct Player: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "player",
        abstract: "Open the full screen player (the default when you just run lunoamp)."
    )

    func run() throws {
        guard Terminal.isInteractive else {
            throw ValidationError("The player needs an interactive terminal.")
        }
        let store = try LibraryStore()
        PlayerApp(store: store, music: MusicController()).run()
    }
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
