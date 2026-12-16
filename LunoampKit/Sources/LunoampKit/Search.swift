import Foundation

/// What the user typed in a search box, split into words and field filters.
///
/// - Plain words must all appear somewhere in the song (title, artist, album,
///   genre or year), in any order: `queen opera`.
/// - Double quotes keep words together: `"night at the"`.
/// - `title:`, `artist:`, `album:` and `genre:` look only in that field, and
///   `year:` matches the release year exactly: `artist:"pink floyd" year:1973`.
///
/// Matching ignores case and accents, so `beyonce` finds Beyoncé.
public struct SearchQuery: Equatable, Sendable {
    public enum Field: String, CaseIterable, Hashable, Sendable {
        case title, artist, album, genre
    }

    /// The text as typed.
    public let text: String
    /// Plain words and quoted phrases, folded for matching.
    public private(set) var terms: [String] = []
    /// Field filters, folded for matching.
    public private(set) var filters: [Field: [String]] = [:]
    /// Release year from `year:`.
    public private(set) var year: Int?

    public init(_ text: String) {
        self.text = text
        for token in Self.tokens(in: text) {
            add(token)
        }
    }

    /// Joins command line words into a query. The shell has already taken the
    /// quotes off, so `artist:"pink floyd"` arrives as one word with a space:
    /// a field filter keeps its value together. Other words with spaces
    /// (`"queen opera"`) are split, so each word must match somewhere.
    public init(arguments: [String]) {
        let parts = arguments.map { argument -> String in
            guard argument.contains(where: \.isWhitespace), !argument.contains(Character("\"")),
                  let colon = argument.firstIndex(of: ":") else { return argument }
            let name = argument[..<colon].lowercased()
            guard name == "year" || Field(rawValue: name) != nil else { return argument }
            let value = String(argument[argument.index(after: colon)...])
            return String(argument[...colon]) + "\"" + value + "\""
        }
        self.init(parts.joined(separator: " "))
    }

    /// Nothing to search for.
    public var isEmpty: Bool { terms.isEmpty && filters.isEmpty && year == nil }

    /// The query has `field:` filters, so it asks for songs only.
    public var hasFilters: Bool { !filters.isEmpty || year != nil }

    /// Lowercases and removes accents, so matching ignores them.
    public static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// The text for a field filter, quoted when it has spaces: `artist:"Pink Floyd"`.
    public static func filter(_ field: Field, _ value: String) -> String {
        let clean = value.replacingOccurrences(of: "\"", with: " ")
        return clean.contains(" ") ? "\(field.rawValue):\"\(clean)\"" : "\(field.rawValue):\(clean)"
    }

    // MARK: - Parsing

    private struct Token {
        var text: String
        /// Began with a quote, so `artist:` inside it is just text.
        var quoted: Bool
    }

    private static let quotes: Set<Character> = ["\"", "\u{201C}", "\u{201D}"]

    private static func tokens(in text: String) -> [Token] {
        var tokens: [Token] = []
        var current = ""
        var startedQuoted = false
        var inQuotes = false
        func finish() {
            let trimmed = current.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { tokens.append(Token(text: trimmed, quoted: startedQuoted)) }
            current = ""
            startedQuoted = false
        }
        for ch in text {
            if quotes.contains(ch) {
                if current.isEmpty && !inQuotes { startedQuoted = true }
                inQuotes.toggle()
            } else if ch.isWhitespace && !inQuotes {
                finish()
            } else {
                current.append(ch)
            }
        }
        finish()
        return tokens
    }

    private mutating func add(_ token: Token) {
        if !token.quoted, let colon = token.text.firstIndex(of: ":") {
            let name = token.text[..<colon].lowercased()
            let value = token.text[token.text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if name == "year" {
                if value.isEmpty { return }
                if let y = Int(value) { year = y; return }
            } else if let field = Field(rawValue: name) {
                if !value.isEmpty { filters[field, default: []].append(Self.fold(value)) }
                return
            }
        }
        terms.append(Self.fold(token.text))
    }
}

/// What a search found. Artists, albums and playlists are only filled for
/// plain words, not for `field:` filters, which ask for songs.
public struct SearchResults: Equatable, Sendable {
    public struct Artist: Equatable, Sendable {
        public let name: String
        public let songCount: Int
        public init(name: String, songCount: Int) {
            self.name = name
            self.songCount = songCount
        }
    }

    public struct Album: Equatable, Sendable {
        public let title: String
        public let artist: String
        public let songCount: Int
        public init(title: String, artist: String, songCount: Int) {
            self.title = title
            self.artist = artist
            self.songCount = songCount
        }
    }

    /// Best matches first, up to the limit.
    public var songs: [LibrarySong] = []
    /// How many songs matched before the limit.
    public var songMatches = 0
    public var artists: [Artist] = []
    public var albums: [Album] = []
    public var playlists: [LibraryPlaylist] = []

    public init() {}

    public var isEmpty: Bool {
        songMatches == 0 && artists.isEmpty && albums.isEmpty && playlists.isEmpty
    }
}

/// Finds songs, artists, albums and playlists. `LibrarySearch` searches a
/// `SongLibrary` on the device; a MusicKit backend could search Apple Music's
/// catalogue behind the same interface.
public protocol SongSearch {
    /// `limit` caps the songs; artists, albums and playlists have their own small cap.
    func search(_ query: SearchQuery, limit: Int) -> SearchResults
}

extension SongSearch {
    public func search(_ text: String, limit: Int = 200) -> SearchResults {
        search(SearchQuery(text), limit: limit)
    }
}

/// Searches a library in memory. Songs are folded once when this is made, so
/// searching on every key press stays quick. Playlists are read from the
/// library at each search, so new and renamed playlists are found too.
public struct LibrarySearch<Library: SongLibrary>: SongSearch {
    private struct Entry {
        let song: LibrarySong
        let title: String
        let artist: String
        let album: String
        let genre: String
        /// Every field, separated so a phrase can't run across two fields.
        let all: String

        func field(_ field: SearchQuery.Field) -> String {
            switch field {
            case .title: return title
            case .artist: return artist
            case .album: return album
            case .genre: return genre
            }
        }
    }

    public let library: Library
    /// How many artists, albums and playlists to return.
    public var listLimit: Int
    private let entries: [Entry]

    public init(library: Library, listLimit: Int = 5) {
        self.library = library
        self.listLimit = listLimit
        entries = library.songs.map { song in
            let title = SearchQuery.fold(song.title)
            let artist = SearchQuery.fold(song.artist)
            let album = SearchQuery.fold(song.album)
            let genre = SearchQuery.fold(song.genre)
            let year = song.year > 0 ? String(song.year) : ""
            return Entry(song: song, title: title, artist: artist, album: album, genre: genre,
                         all: [title, artist, album, genre, year].joined(separator: "\u{1F}"))
        }
    }

    public func search(_ query: SearchQuery, limit: Int) -> SearchResults {
        var results = SearchResults()
        guard !query.isEmpty else { return results }

        var scored: [(index: Int, score: Int)] = []
        for (index, entry) in entries.enumerated() where matches(entry, query) {
            scored.append((index, score(entry, query)))
        }
        // Best score first; equal scores keep the library's order.
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
        results.songMatches = scored.count
        results.songs = scored.prefix(max(0, limit)).map { entries[$0.index].song }

        guard !query.hasFilters, !query.terms.isEmpty else { return results }

        var artists: [String: (name: String, count: Int)] = [:]
        var albums: [String: (title: String, artist: String, count: Int)] = [:]
        for entry in entries {
            if query.terms.allSatisfy({ entry.artist.contains($0) }) {
                artists[entry.artist, default: (name: entry.song.artist, count: 0)].count += 1
            }
            if !entry.album.isEmpty {
                let haystack = entry.album + "\u{1F}" + entry.artist
                if query.terms.allSatisfy({ haystack.contains($0) }) {
                    albums[haystack, default: (title: entry.song.album, artist: entry.song.artist, count: 0)].count += 1
                }
            }
        }
        results.artists = artists.values
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .prefix(listLimit)
            .map { SearchResults.Artist(name: $0.name, songCount: $0.count) }
        results.albums = albums.values
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .prefix(listLimit)
            .map { SearchResults.Album(title: $0.title, artist: $0.artist, songCount: $0.count) }
        results.playlists = Array(library.playlists.filter { playlist in
            let name = SearchQuery.fold(playlist.name)
            return query.terms.allSatisfy { name.contains($0) }
        }.prefix(listLimit))
        return results
    }

    private func matches(_ entry: Entry, _ query: SearchQuery) -> Bool {
        for term in query.terms where !entry.all.contains(term) { return false }
        for (field, values) in query.filters {
            let haystack = entry.field(field)
            for value in values where !haystack.contains(value) { return false }
        }
        if let year = query.year, entry.song.year != year { return false }
        return true
    }

    /// Higher for words that start the title, then words in the title, then the artist.
    private func score(_ entry: Entry, _ query: SearchQuery) -> Int {
        var score = 0
        for term in query.terms {
            if entry.title.hasPrefix(term) {
                score += 6
            } else if entry.title.contains(" " + term) {
                score += 4
            } else if entry.title.contains(term) {
                score += 2
            }
            if entry.artist.hasPrefix(term) || entry.artist.contains(" " + term) { score += 2 }
        }
        if !query.terms.isEmpty, entry.title == query.terms.joined(separator: " ") { score += 10 }
        return score
    }
}
