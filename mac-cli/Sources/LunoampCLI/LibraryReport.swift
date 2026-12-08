import Foundation
import iTunesLibrary

/// A summary of the user's Music app library, read with Apple's
/// iTunesLibrary framework. Codable so it can be printed as JSON.
struct LibraryReport: Codable {
    struct Totals: Codable {
        var tracks = 0
        var albums = 0
        var artists = 0
        var genres = 0
        var durationSeconds = 0
        var localFileBytes: UInt64 = 0
    }

    struct Sources: Codable {
        /// Files on this Mac (imported or downloaded, not DRM protected).
        var localFiles = 0
        /// Apple Music or iCloud Music Library items that are not a local file.
        var cloudOnly = 0
        /// Downloaded Apple Music tracks (DRM protected files on disk).
        var drmProtected = 0
        /// Local files the library points at that no longer exist on disk.
        var missingFiles = 0
    }

    struct Count: Codable {
        var name: String
        var count: Int
    }

    struct PlayedSong: Codable {
        var title: String
        var artist: String
        var plays: Int
    }

    struct Playlist: Codable {
        var name: String
        var kind: String
        var tracks: Int
        var durationSeconds: Int
    }

    var generatedAt: Date
    var mediaFolder: String?
    var totals = Totals()
    var sources = Sources()
    var topArtists: [Count] = []
    var topGenres: [Count] = []
    var fileKinds: [Count] = []
    var mostPlayed: [PlayedSong] = []
    var playlists: [Playlist] = []
}

// MARK: - Loading

enum LibraryError: Error, CustomStringConvertible {
    case cannotOpen(Error)

    var description: String {
        switch self {
        case .cannotOpen(let error):
            return """
            Could not open your Music library: \(error.localizedDescription)

            Check System Settings > Privacy & Security > Media & Apple Music,
            and turn on access for your terminal app (Terminal, iTerm, VS Code...).
            Then run the command again.
            """
        }
    }
}

extension LibraryReport {
    static func openLibrary() throws -> ITLibrary {
        do {
            return try ITLibrary(apiVersion: "1.0")
        } catch {
            throw LibraryError.cannotOpen(error)
        }
    }

    static func load(top: Int, includeAllMedia: Bool) throws -> LibraryReport {
        make(from: try openLibrary(), top: top, includeAllMedia: includeAllMedia)
    }

    static func make(from library: ITLibrary, top: Int, includeAllMedia: Bool) -> LibraryReport {
        let items = library.allMediaItems.filter { includeAllMedia || $0.mediaKind == .kindSong }
        var report = LibraryReport(generatedAt: Date(), mediaFolder: library.mediaFolderLocation?.path)

        var albums = Set<String>()
        var artistCounts: [String: Int] = [:]
        var genreCounts: [String: Int] = [:]
        var kindCounts: [String: Int] = [:]
        let fileManager = FileManager.default

        for item in items {
            let artist = item.artist?.name ?? "Unknown Artist"
            let albumArtist = item.album.albumArtist ?? artist
            albums.insert("\(albumArtist)\u{1F}\(item.album.title ?? "")")
            artistCounts[artist, default: 0] += 1
            if !item.genre.isEmpty { genreCounts[item.genre, default: 0] += 1 }
            kindCounts[item.kind ?? "Unknown", default: 0] += 1

            report.totals.tracks += 1
            report.totals.durationSeconds += item.totalTime / 1000

            if item.locationType == .file, let url = item.location {
                if item.isDRMProtected {
                    report.sources.drmProtected += 1
                } else {
                    report.sources.localFiles += 1
                }
                if fileManager.fileExists(atPath: url.path) {
                    report.totals.localFileBytes += item.fileSize
                } else {
                    report.sources.missingFiles += 1
                }
            } else {
                report.sources.cloudOnly += 1
            }
        }

        report.totals.albums = albums.count
        report.totals.artists = artistCounts.count
        report.totals.genres = genreCounts.count
        report.topArtists = topCounts(artistCounts, limit: top)
        report.topGenres = topCounts(genreCounts, limit: top)
        report.fileKinds = topCounts(kindCounts, limit: kindCounts.count)

        report.mostPlayed = items
            .filter { $0.playCount > 0 }
            .sorted { $0.playCount > $1.playCount }
            .prefix(top)
            .map { PlayedSong(title: $0.title, artist: $0.artist?.name ?? "Unknown Artist", plays: $0.playCount) }

        // Only playlists the user made or sees: skip the whole-library list
        // and built-in ones such as Music, Movies or Purchased.
        report.playlists = library.allPlaylists
            .filter { !$0.isPrimary && $0.distinguishedKind.rawValue == 0 && $0.isVisible }
            .map { playlist in
                Playlist(
                    name: playlist.name,
                    kind: kindName(playlist.kind),
                    tracks: playlist.items.count,
                    durationSeconds: playlist.items.reduce(0) { $0 + $1.totalTime / 1000 }
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        return report
    }

    private static func topCounts(_ counts: [String: Int], limit: Int) -> [Count] {
        counts
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit)
            .map { Count(name: $0.key, count: $0.value) }
    }

    private static func kindName(_ kind: ITLibPlaylistKind) -> String {
        switch kind {
        case .regular: return "playlist"
        case .smart: return "smart"
        case .folder: return "folder"
        case .genius: return "genius"
        default: return "other"
        }
    }
}

// MARK: - Output

extension LibraryReport {
    func jsonString() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }

    func text(showPlaylists: Bool) -> String {
        var out: [String] = []
        let folders = playlists.filter { $0.kind == "folder" }.count
        let smart = playlists.filter { $0.kind == "smart" }.count

        out.append("Music library report")
        out.append(String(repeating: "=", count: 20))
        if let mediaFolder { out.append("Media folder: \(mediaFolder)") }
        out.append("")
        out.append(row("Songs", "\(totals.tracks)"))
        out.append(row("Albums", "\(totals.albums)"))
        out.append(row("Artists", "\(totals.artists)"))
        out.append(row("Genres", "\(totals.genres)"))
        out.append(row("Playlists", "\(playlists.count - folders) (\(smart) smart, \(folders) folders)"))
        out.append(row("Total time", formatDuration(totals.durationSeconds)))
        out.append(row("Size on disk", ByteCountFormatter.string(fromByteCount: Int64(totals.localFileBytes), countStyle: .file)))

        out.append("")
        out.append("Where the songs are")
        out.append(row("Local files", "\(sources.localFiles)"))
        out.append(row("Downloaded (DRM)", "\(sources.drmProtected)"))
        out.append(row("Cloud only", "\(sources.cloudOnly)"))
        if sources.missingFiles > 0 {
            out.append(row("Missing files", "\(sources.missingFiles)"))
        }

        section(&out, "Top artists", topArtists.map { ($0.name, "\($0.count)") })
        section(&out, "Top genres", topGenres.map { ($0.name, "\($0.count)") })
        section(&out, "Most played", mostPlayed.map { ("\($0.title) - \($0.artist)", "\($0.plays)") })
        section(&out, "File kinds", fileKinds.map { ($0.name, "\($0.count)") })

        if showPlaylists {
            section(&out, "Playlists", playlists.filter { $0.kind != "folder" }.map {
                ($0.kind == "playlist" ? $0.name : "\($0.name) [\($0.kind)]",
                 "\($0.tracks) songs, \(formatDuration($0.durationSeconds))")
            })
        }

        return out.joined(separator: "\n")
    }

    private func section(_ out: inout [String], _ title: String, _ rows: [(String, String)]) {
        guard !rows.isEmpty else { return }
        out.append("")
        out.append(title)
        for (index, (name, value)) in rows.enumerated() {
            out.append(row("\(index + 1). \(name)", value))
        }
    }

    private func row(_ label: String, _ value: String) -> String {
        let width = 44
        let trimmed = label.count > width - 2 ? String(label.prefix(width - 3)) + "…" : label
        return "  " + trimmed.padding(toLength: width, withPad: " ", startingAt: 0) + value
    }

    private func formatDuration(_ seconds: Int) -> String {
        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60
        if days > 0 { return "\(days)d \(hours)h \(minutes)m" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m \(seconds % 60)s"
    }
}
