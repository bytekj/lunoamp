import Foundation
import LunoampKit

/// The full screen player: tabs along the top, a list in the middle, LED
/// meters, and the player bar at the bottom. Playback runs in the Music app;
/// lunoamp keeps its own queue so next and previous stay in the playlist.
final class PlayerApp {
    enum Tab: Int, CaseIterable {
        case nowPlaying, playlists, songs, search, library

        var title: String {
            switch self {
            case .nowPlaying: return "Now Playing"
            case .playlists: return "Playlists"
            case .songs: return "Songs"
            case .search: return "Search"
            case .library: return "Library"
            }
        }
    }

    enum Focus { case content, player }

    private struct ListPosition {
        var selected = 0
        var offset = 0
    }

    private typealias Song = LibraryStore.Song
    private typealias Playlist = LibraryStore.Playlist

    private let store: LibraryStore
    private let music: MusicController
    private let editor: MusicPlaylistEditor
    private let searcher: LibrarySearch<LibraryStore>
    private let terminal = Terminal()

    private var tab: Tab = .nowPlaying
    private var focus: Focus = .content
    private var positions: [String: ListPosition] = [:]
    private var openPlaylist: Playlist?
    private var state = PlaybackState()
    private var lastPoll = Date.distantPast
    private var running = true
    /// Keep the Now Playing list on the song that is playing, until the user moves.
    private var followPlaying = true
    private var contentHeight = 10
    private var songCache: [String: [Song]] = [:]
    private var meter = LevelMeter()

    /// lunoamp's own queue: the list the user started playing from.
    private var queue: PlayQueue?
    /// After lunoamp asks Music to play a song, ignore other songs until this time,
    /// so a poll that still shows the old song isn't mistaken for a change.
    private var expectUntil = Date.distantPast
    /// A short message shown in the shortcuts bar, and when it disappears.
    private var flash: (text: String, until: Date)?
    private let updates = UpdateChecker()
    /// Showing the update steps in place of the list.
    private var showingUpdateSteps = false

    // Search tab
    private var searchInput = LineInput()
    /// Typing goes into the search box instead of acting as shortcuts.
    private var searchEditing = false
    private var searchResults = SearchResults()
    private var searchRows: [SearchRow] = []

    // Playlist editing
    /// Choosing a playlist to add songs to, shown in place of the list.
    private var picker: PlaylistPicker?
    /// Typing a name for a new playlist, over the picker.
    private var newPlaylistName: LineInput?
    /// A yes/no question in the shortcuts bar, before removing a song.
    private var pendingRemoval: PendingRemoval?

    private enum SearchRow {
        case playlist(Playlist)
        case artist(SearchResults.Artist)
        case album(SearchResults.Album)
        case song(Song)
    }

    private struct PlaylistPicker {
        let songs: [Song]
        /// Playlists whose songs can be changed. Row 0 is "New playlist".
        let choices: [Playlist]
        var position = ListPosition()
        var rowCount: Int { choices.count + 1 }
    }

    private struct PendingRemoval {
        let playlist: Playlist
        /// Row in the list on screen.
        let row: Int
        let song: Song
    }

    init(store: LibraryStore, music: MusicController, editor: MusicPlaylistEditor = MusicPlaylistEditor()) {
        self.store = store
        self.music = music
        self.editor = editor
        self.searcher = LibrarySearch(library: store)
    }

    func run() {
        terminal.start()
        defer { terminal.stop() }
        while running {
            if Date().timeIntervalSince(lastPoll) >= pollInterval { refresh() }
            updates.checkIfDue()
            meter.update(playing: state.status == .playing, position: state.currentPosition(), trackID: state.trackID)
            render()
            // About 20 frames a second while the meters move, 5 when idle.
            let wait = state.status == .playing || meter.isActive ? 50 : 200
            for key in KeyParser.parse(terminal.readBytes(timeoutMs: wait)) {
                handle(key)
                if !running { break }
            }
        }
    }

    // MARK: - Player state and queue

    /// Poll faster near the end of a song, so the next song in the queue
    /// starts before Music picks something else.
    private var pollInterval: Double {
        guard state.status == .playing, state.duration > 0 else { return 1 }
        return state.duration - state.currentPosition() < 2.5 ? 0.25 : 1
    }

    private func refresh() {
        let previous = state
        state = music.state()
        lastPoll = Date()
        if state.trackID != previous.trackID { followPlaying = true }
        followQueue(previous: previous)
    }

    /// Keeps lunoamp's queue in step with Music.
    private func followQueue(previous: PlaybackState) {
        guard var q = queue, let expected = q.currentID else { return }
        if state.trackID == expected { expectUntil = .distantPast; return }
        if Date() < expectUntil { return }

        let endedNaturally = previous.trackID == expected
            && (previous.duration - previous.currentPosition() < 3 || state.status == .stopped)

        if let now = state.trackID, let index = q.songIDs.firstIndex(of: now),
           index == q.index + 1 || !endedNaturally {
            // Music went to the next song itself, or the user picked another
            // song of the same list in Music: follow along.
            q.index = index
            queue = q
            return
        }

        guard state.trackID != nil, previous.trackID == expected else {
            if state.trackID != nil { queue = nil }
            return
        }

        // Music jumped to a song outside our list. That happens when a song
        // ends, and also when the keyboard's media keys (or Music's own
        // buttons) skip, because Music doesn't know lunoamp's list.
        // If the user deliberately started another of their playlists in
        // Music, let Music lead; otherwise put the right song back.
        let musicSwitchedPlaylist = state.playlistID != nil
            && state.playlistID != previous.playlistID
            && state.playlistID != q.musicPlaylistID
            && store.playlists.contains { $0.id == state.playlistID }
        if musicSwitchedPlaylist {
            queue = nil
        } else {
            step(by: 1)
        }
    }

    /// Starts playing the queue's current song.
    private func playQueue(_ q: PlayQueue) {
        guard let id = q.currentID else { return }
        queue = q
        music.play(trackID: id, inPlaylist: q.musicPlaylistID)
        expectUntil = Date().addingTimeInterval(3)
        followPlaying = true
        commandSent()
    }

    private func step(by delta: Int) {
        guard var q = queue else {
            // No queue of ours: let Music decide.
            if delta > 0 { music.next() } else { music.previous() }
            commandSent()
            return
        }
        if delta < 0, state.currentPosition() > 3 {
            music.restartSong()
            commandSent()
            return
        }
        if q.isRadio, delta > 0, q.index + 3 >= q.songIDs.count { extendRadio(&q) }
        let target = q.index + delta
        guard q.songIDs.indices.contains(target) else {
            showFlash(delta > 0 ? "That was the last song of \(q.title)." : "Already at the first song.")
            queue = q
            return
        }
        q.index = target
        playQueue(q)
    }

    private func startRadio() {
        guard let seedID = state.trackID, !state.title.isEmpty else {
            showFlash("Play a song first, then press ⌥R to start a radio from it.")
            return
        }
        let picks = RadioBuilder.songs(
            seedID: seedID, seedTitle: state.title, seedArtist: state.artist,
            from: store, excluding: [seedID]
        )
        guard !picks.isEmpty else {
            showFlash("No similar songs in your library for \(state.title).")
            return
        }
        // The seed keeps playing; the radio carries on after it.
        queue = PlayQueue(source: .radio(seed: state.title), songIDs: [seedID] + picks.map(\.id), index: 0)
        tab = .nowPlaying
        focus = .content
        followPlaying = true
        showFlash("Radio from \(state.title): \(picks.count) songs from your library.")
    }

    private func extendRadio(_ q: inout PlayQueue) {
        guard let current = q.currentID, let song = store.songsByID[current] else { return }
        let more = RadioBuilder.songs(
            seedID: current, seedTitle: song.title, seedArtist: song.artist,
            from: store, excluding: Set(q.songIDs), count: 30
        )
        q.songIDs += more.map(\.id)
    }

    /// Ask for fresh player state on the next loop, right after a command.
    private func commandSent() {
        lastPoll = .distantPast
    }

    private func showFlash(_ text: String) {
        flash = (text, Date().addingTimeInterval(5))
    }

    // MARK: - Lists

    private func songs(of playlist: Playlist) -> [Song] {
        if let cached = songCache[playlist.id] { return cached }
        let list = store.songs(in: playlist)
        songCache[playlist.id] = list
        return list
    }

    /// Songs for Now Playing: lunoamp's queue, or else Music's current playlist.
    private var nowPlayingSongs: [Song]? {
        if let q = queue {
            if q.source == .songs { return store.songs }
            if case .playlist(let id, _) = q.source, let playlist = store.allPlaylists[id] {
                return songs(of: playlist)
            }
            return q.songIDs.compactMap { store.songsByID[$0] }
        }
        return musicPlaylist.map(songs(of:))
    }

    private var musicPlaylist: Playlist? {
        state.playlistID.flatMap { store.allPlaylists[$0] }
    }

    /// The songs shown in the current list, or nil when it isn't a song list.
    private var currentSongs: [Song]? {
        switch tab {
        case .nowPlaying: return nowPlayingSongs
        case .playlists: return openPlaylist.map(songs(of:))
        case .songs: return store.songs
        case .search, .library: return nil
        }
    }

    private var listKey: String {
        switch tab {
        case .nowPlaying: return "now:" + (queue?.title ?? state.playlistID ?? "")
        case .playlists: return openPlaylist.map { "playlist:\($0.id)" } ?? "playlists"
        case .songs: return "songs"
        case .search: return "search"
        case .library: return "library"
        }
    }

    private var listCount: Int {
        if let songs = currentSongs { return songs.count }
        switch tab {
        case .playlists: return store.playlists.count
        case .search: return searchRows.count
        case .library: return store.reportLines.count
        default: return 0
        }
    }

    private var isSelectable: Bool { tab != .library }

    private var nextSong: Song? {
        queue?.nextID.flatMap { store.songsByID[$0] }
    }

    /// Row of the playing song in the Now Playing list.
    private var playingIndex: Int? {
        if let q = queue, q.currentID == state.trackID { return q.index }
        return nowPlayingSongs?.firstIndex { $0.id == state.trackID }
    }

    private var header: String {
        switch tab {
        case .nowPlaying:
            var title: String
            if let q = queue {
                title = q.title
            } else if let playlist = musicPlaylist {
                title = "Playlist: \(playlist.name)"
            } else {
                switch state.status {
                case .notRunning: return "Music isn't open. Pick a song in Playlists or Songs to start."
                case .stopped: return "Nothing playing. Pick a song in Playlists or Songs."
                default: return "Playing from outside your playlists. Press ⌥R to start a radio from this song."
                }
            }
            title += " · \(nowPlayingSongs?.count ?? 0) songs"
            if let next = nextSong {
                title += "   Up next: \(next.title) — \(next.artist)"
            } else if queue != nil {
                title += "   Last song"
            }
            return title
        case .playlists:
            if let playlist = openPlaylist {
                return "‹ \(playlist.name) · \(songs(of: playlist).count) songs"
            }
            return "\(store.playlists.count) playlists"
        case .songs:
            return "\(store.songs.count) songs"
        case .search:
            return ""
        case .library:
            return "Library report"
        }
    }

    // MARK: - Keys

    private func handle(_ key: Key) {
        if key == .ctrlC {
            running = false
            return
        }
        if pendingRemoval != nil {
            answerRemoval(key)
            return
        }
        if newPlaylistName != nil {
            handleNewPlaylistName(key)
            return
        }
        if picker != nil {
            handlePicker(key)
            return
        }
        if searchEditing, handleSearchInput(key) {
            return
        }

        switch key {
        case .char("q"):
            running = false
            return
        case .navLeft, .backTab:
            switchTab(by: -1)
            return
        case .navRight, .tab:
            switchTab(by: 1)
            return
        case .navUp:
            tab = .nowPlaying
            focus = .content
            followPlaying = true
            return
        case .navDown:
            focus = .player
            return
        case .alt("r"):
            startRadio()
            return
        case .char("u"):
            showingUpdateSteps.toggle()
            return
        case .escape where showingUpdateSteps:
            showingUpdateSteps = false
            return
        case .char(" "):
            music.playPause()
            commandSent()
            return
        case .char("n"):
            step(by: 1)
            return
        case .char("p"):
            step(by: -1)
            return
        case .char(let c) where c >= "1" && c <= "5":
            if let number = Int(String(c)), let target = Tab(rawValue: number - 1) {
                tab = target
                focus = .content
                if tab == .search, searchInput.text.isEmpty { searchEditing = true }
            }
            return
        case .char("/"):
            tab = .search
            focus = .content
            searchEditing = true
            return
        case .char("a"):
            startAddingToPlaylist()
            return
        case .char("d") where focus == .content && tab == .playlists && openPlaylist != nil:
            askToRemoveSelectedSong()
            return
        case .char("e") where focus == .content && tab == .playlists:
            exportPlaylist()
            return
        default:
            break
        }

        if focus == .player {
            switch key {
            case .left: step(by: -1)
            case .right: step(by: 1)
            case .enter: music.playPause(); commandSent()
            case .up, .escape: focus = .content
            default: break
            }
            return
        }

        let key0 = listKey
        var pos = positions[key0] ?? ListPosition()
        let count = listCount
        let page = max(1, contentHeight - 1)

        if !isSelectable {
            switch key {
            case .up, .char("k"): pos.offset -= 1
            case .down, .char("j"): pos.offset += 1
            case .pageUp: pos.offset -= page
            case .pageDown: pos.offset += page
            case .home, .char("g"): pos.offset = 0
            case .end, .char("G"): pos.offset = count
            default: break
            }
            pos.offset = max(0, min(pos.offset, count - contentHeight))
            positions[key0] = pos
            return
        }

        switch key {
        case .up, .char("k"): pos.selected -= 1
        case .down, .char("j"): pos.selected += 1
        case .pageUp: pos.selected -= page
        case .pageDown: pos.selected += page
        case .home, .char("g"): pos.selected = 0
        case .end, .char("G"): pos.selected = count - 1
        case .enter:
            activate(pos.selected)
            return
        case .escape, .backspace, .left:
            if tab == .playlists, openPlaylist != nil {
                openPlaylist = nil
            } else if tab == .search, key == .backspace {
                // Backspace goes back to typing in the search box.
                searchEditing = true
                if !searchInput.text.isEmpty {
                    searchInput.text.removeLast()
                    runSearch()
                }
            }
            return
        default:
            return
        }
        if tab == .nowPlaying { followPlaying = false }
        pos.selected = max(0, min(pos.selected, count - 1))
        positions[key0] = pos
    }

    private func switchTab(by step: Int) {
        let all = Tab.allCases.count
        tab = Tab(rawValue: (tab.rawValue + step + all) % all) ?? .nowPlaying
        focus = .content
        if tab == .search, searchInput.text.isEmpty { searchEditing = true }
    }

    private func activate(_ index: Int) {
        switch tab {
        case .nowPlaying:
            if var q = queue {
                guard q.songIDs.indices.contains(index) else { return }
                q.index = index
                playQueue(q)
            } else if let playlist = musicPlaylist {
                play(playlist, from: index)
            }
        case .playlists:
            if let playlist = openPlaylist {
                play(playlist, from: index)
                tab = .nowPlaying
            } else if index < store.playlists.count {
                openPlaylist = store.playlists[index]
            }
        case .songs:
            guard index < store.songs.count else { return }
            playQueue(PlayQueue(source: .songs, songIDs: store.songs.map(\.id), index: index))
        case .search:
            activateSearchRow(index)
        case .library:
            break
        }
    }

    private func play(_ playlist: Playlist, from index: Int) {
        let list = songs(of: playlist)
        guard index < list.count else { return }
        playQueue(PlayQueue(source: .playlist(id: playlist.id, name: playlist.name),
                            songIDs: list.map(\.id), index: index))
    }

    // MARK: - Drawing

    private func render() {
        let (rows, cols) = terminal.size()
        // Leave the last column empty so a line never wraps.
        let width = cols - 1
        var out = ""
        func line(_ row: Int, _ text: String) {
            out += "\u{1B}[\(row);1H" + text + Style.reset + "\u{1B}[K"
        }

        guard rows >= 11, width >= 40 else {
            out = "\u{1B}[2J"
            line(1, "Make the window bigger (at least 41×11).")
            terminal.output(out)
            return
        }

        contentHeight = rows - 9
        line(1, tabBar(width: width))

        if showingUpdateSteps {
            line(2, Style.bold + Text.fit(" How to update lunoamp   (u or esc to close)", width))
            let latest: String? = {
                if case .available(let v) = updates.status { return v }
                return nil
            }()
            let steps = Installation.updateSteps(latest: latest)
            for r in 0..<contentHeight {
                line(3 + r, r < steps.count ? Text.fit("   " + steps[r], width) : "")
            }
            drawBottom(rows: rows, width: width, line: line)
            terminal.output(out)
            return
        }
        if picker != nil {
            drawPicker(width: width, line: line)
            drawBottom(rows: rows, width: width, line: line)
            terminal.output(out)
            return
        }
        if tab == .search {
            line(2, searchHeader(width: width))
        } else {
            line(2, Style.dim + Text.fit(" " + header, width))
        }

        let key0 = listKey
        var pos = positions[key0] ?? ListPosition()
        let count = listCount
        let playing = tab == .nowPlaying ? playingIndex : nil
        if followPlaying, let index = playing {
            pos.selected = index
            pos.offset = max(0, index - contentHeight / 3)
        }
        if isSelectable {
            pos.selected = max(0, min(pos.selected, count - 1))
            if pos.selected < pos.offset { pos.offset = pos.selected }
            if pos.selected >= pos.offset + contentHeight { pos.offset = pos.selected - contentHeight + 1 }
        }
        pos.offset = max(0, min(pos.offset, count - contentHeight))
        positions[key0] = pos

        let upNext = queue != nil ? playing.map { $0 + 1 } : nil
        for r in 0..<contentHeight {
            let index = pos.offset + r
            guard index < count else {
                line(3 + r, count == 0 && r == 0 ? Style.dim + "   Nothing here yet." : "")
                continue
            }
            var (marker, text) = row(index, width: width - 3)
            if index == upNext, marker == "  " { marker = Style.cyan + "» " }
            let selected = isSelectable && index == pos.selected
            let highlight = selected ? (focus == .content ? Style.inverse : Style.bold) : ""
            line(3 + r, " " + marker + Style.reset + highlight + text)
        }

        drawBottom(rows: rows, width: width, line: line)
        terminal.output(out)
    }

    /// Meters, player bar, update status and shortcuts: the bottom seven lines.
    private func drawBottom(rows: Int, width: Int, line: (Int, String) -> Void) {
        line(rows - 6, meter.line(channel: 0, width: width))
        line(rows - 5, meter.line(channel: 1, width: width))
        line(rows - 4, separator(width: width))
        line(rows - 3, nowPlayingLine(width: width))
        line(rows - 2, progressLine(width: width))
        line(rows - 1, updateLine(width: width))
        line(rows, shortcutsLine(width: width))
    }

    private func updateLine(width: Int) -> String {
        switch updates.status {
        case .available(let latest):
            return Style.bold + Style.yellow
                + Text.fit(" ⬆ Update available: lunoamp \(latest) (you have \(LunoampVersion.current)). Press u for how to update.", width)
        case .upToDate:
            return Style.dim + Text.fit(" lunoamp \(LunoampVersion.current) · up to date", width)
        case .checking:
            return Style.dim + Text.fit(" lunoamp \(LunoampVersion.current) · checking for updates…", width)
        case .notPublished:
            return Style.dim + Text.fit(" lunoamp \(LunoampVersion.current) · no version published on GitHub's main branch yet", width)
        case .failed:
            return Style.dim + Text.fit(" lunoamp \(LunoampVersion.current) · couldn't reach GitHub to check for updates (offline?)", width)
        case .disabled:
            return Style.dim + Text.fit(" lunoamp \(LunoampVersion.current)", width)
        }
    }

    private func tabBar(width: Int) -> String {
        var out = Style.bold + Style.cyan + " lunoamp " + Style.reset
        var used = 9
        for t in Tab.allCases {
            let label = " \(t.title) "
            let w = Text.width(label) + 1
            guard used + w <= width else { break }
            out += " " + (t == tab ? Style.activeTab : Style.dim) + label + Style.reset
            used += w
        }
        return out
    }

    /// A two column marker (playing / paused / current playlist) and the row text.
    private func row(_ index: Int, width: Int) -> (String, String) {
        if let songs = currentSongs {
            let song = songs[index]
            return (marker(forTrack: song.id), songRow(song, width: width))
        }
        switch tab {
        case .playlists:
            let playlist = store.playlists[index]
            let isPlaying = queue.map { $0.musicPlaylistID == playlist.id }
                ?? (playlist.id == state.playlistID && state.status != .notRunning)
            let mark = isPlaying ? Style.green + "♪ " : "  "
            let kind = playlist.kind == "playlist" ? "" : "  [\(playlist.kind)]"
            let right = "\(songs(of: playlist).count) songs"
            return (mark, Text.fit(playlist.name + kind, width - 12) + Text.right(right, 12))
        case .search:
            return searchRow(index, width: width)
        case .library:
            return ("  ", Text.fit(store.reportLines[index], width))
        default:
            return ("  ", Text.fit("", width))
        }
    }

    private func marker(forTrack id: String) -> String {
        guard id == state.trackID else { return "  " }
        switch state.status {
        case .playing: return Style.green + Style.bold + "▶ "
        case .paused: return Style.yellow + Style.bold + "‖ "
        default: return Style.dim + "■ "
        }
    }

    private func songRow(_ song: Song, width: Int) -> String {
        let timeWidth = 7
        let rest = max(10, width - timeWidth)
        let titleWidth = rest * 45 / 100
        let artistWidth = rest * 28 / 100
        let albumWidth = rest - titleWidth - artistWidth
        return Text.fit(song.title, titleWidth - 1) + " "
            + Text.fit(song.artist, artistWidth - 1) + " "
            + Text.fit(song.album, albumWidth)
            + Text.right(Text.time(Double(song.durationMs) / 1000), timeWidth)
    }

    private func separator(width: Int) -> String {
        if focus == .player {
            let label = "─ PLAYER "
            return Style.cyan + Style.bold + label + String(repeating: "─", count: max(0, width - Text.width(label)))
        }
        return Style.dim + String(repeating: "─", count: width)
    }

    private func nowPlayingLine(width: Int) -> String {
        let badge: (style: String, text: String)
        switch state.status {
        case .playing: badge = (Style.playingBadge, " ▶ PLAYING ")
        case .paused: badge = (Style.pausedBadge, " ‖ PAUSED ")
        case .stopped: badge = (Style.stoppedBadge, " ■ STOPPED ")
        case .notRunning: badge = (Style.idleBadge, " ○ MUSIC OFF ")
        case .other: badge = (Style.idleBadge, " … ")
        }
        let rest = width - Text.width(badge.text) - 2
        var info = state.trackID == nil ? "No song" : state.title
        if !state.artist.isEmpty { info += " — " + state.artist }
        if !state.album.isEmpty { info += " · " + state.album }

        var sourceName = state.playlistName
        if let q = queue {
            switch q.source {
            case .playlist(_, let name): sourceName = name
            case .songs: sourceName = "All songs"
            case .search: sourceName = "Search"
            case .radio: sourceName = "Radio"
            }
        }
        var sourcePart = ""
        var infoWidth = rest
        if let name = sourceName, state.trackID != nil {
            let w = min(30, rest / 3)
            sourcePart = Style.reset + Style.dim + Text.right("♪ " + name, w)
            infoWidth = rest - w
        }
        return " " + badge.style + badge.text + Style.reset + " " + Style.bold + Text.fit(info, infoWidth) + sourcePart
    }

    private func progressLine(width: Int) -> String {
        let position = state.currentPosition()
        let left = " " + Text.right(Text.time(position), 8) + " "
        let right = " " + Text.time(state.duration)
        let barWidth = max(0, width - Text.width(left) - Text.width(right))
        let ratio = state.duration > 0 ? min(1, max(0, position / state.duration)) : 0
        let filled = Int(Double(barWidth) * ratio)
        let color: String
        switch state.status {
        case .playing: color = Style.green
        case .paused: color = Style.yellow
        default: color = Style.dim
        }
        return left + color + String(repeating: "━", count: filled) + Style.reset + Style.dim
            + String(repeating: "─", count: barWidth - filled) + Style.reset + right
    }

    /// The bottom line: shortcuts for what is on screen right now.
    private func shortcutsLine(width: Int) -> String {
        if let error = music.lastError {
            return Style.red + Text.fit(" " + error, width)
        }
        if let pending = pendingRemoval {
            return Style.bold + Style.yellow
                + Text.fit(" Remove \(pending.song.title) from \(pending.playlist.name)? It stays in your library. y removes, any other key keeps it.", width)
        }
        if let flash, flash.until > Date() {
            return Style.yellow + Text.fit(" " + flash.text, width)
        }

        var keys: [(String, String)] = []
        if newPlaylistName != nil {
            keys = [("⏎", "make playlist"), ("esc", "back")]
        } else if picker != nil {
            keys = [("⏎", "add to this playlist"), ("↑↓", "choose"), ("esc", "cancel")]
        } else if searchEditing {
            keys = [("type", "to search"), ("⏎ ↓", "to results"), ("esc", "stop typing"), ("tab", "next tab")]
        } else if focus == .player {
            keys = [("← →", "prev/next"), ("space", "play/pause"), ("a", "add to playlist"), ("⌥R", "radio"), ("↑", "back to list")]
        } else {
            switch tab {
            case .nowPlaying:
                keys = [("⏎", "play"), ("space", "play/pause"), ("n p", "next/prev"), ("/", "search"),
                        ("a", "add to playlist"), ("⌥R", "radio")]
            case .playlists:
                keys = openPlaylist == nil
                    ? [("⏎", "open playlist"), ("e", "export"), ("/", "search"), ("space", "play/pause"), ("⌥R", "radio")]
                    : [("⏎", "play from here"), ("esc", "back"), ("a", "add to playlist"), ("d", "remove"),
                       ("e", "export"), ("space", "play/pause")]
            case .songs:
                keys = [("⏎", "play"), ("/", "search"), ("a", "add to playlist"), ("space", "play/pause"),
                        ("n p", "next/prev"), ("⌥R", "radio")]
            case .search:
                keys = [("⏎", "play / open"), ("/", "edit search"), ("a", "add to playlist"), ("space", "play/pause"),
                        ("n p", "next/prev")]
            case .library:
                keys = [("↑↓", "scroll"), ("/", "search"), ("space", "play/pause")]
            }
            keys += [("⌘/⌥ ← →", "tabs"), ("⌘/⌥ ↑", "now playing"), ("⌘/⌥ ↓", "player")]
        }
        if case .available = updates.status { keys.insert(("u", "update"), at: 0) }
        if showingUpdateSteps { keys = [("u esc", "close update steps")] }
        let typing = searchEditing || newPlaylistName != nil
        keys.append(typing ? ("ctrl-C", "quit") : ("q", "quit"))

        var out = ""
        var used = 0
        for (key, label) in keys {
            let w = Text.width(" \(key) \(label) ")
            guard used + w <= width else { break }
            out += " " + Style.bold + Style.cyan + key + Style.reset + Style.dim + " " + label + Style.reset
            used += w
        }
        return out
    }
}

// MARK: - Search

extension PlayerApp {
    /// Keys while typing in the search box. Returns false for keys the
    /// normal handling should take, such as switching tabs.
    private func handleSearchInput(_ key: Key) -> Bool {
        switch key {
        case .tab, .backTab, .navLeft, .navRight, .navUp, .navDown:
            searchEditing = false
            return false
        case .down:
            searchEditing = false
            return true
        case .up, .left, .right, .pageUp, .pageDown, .home, .end:
            return true
        default:
            break
        }
        switch searchInput.handle(key) {
        case .changed: runSearch()
        case .submit, .cancel: searchEditing = false
        case .ignored: break
        }
        return true
    }

    /// Searches as the user types: playlists, artists and albums first, then songs.
    private func runSearch() {
        searchResults = searcher.search(SearchQuery(searchInput.text), limit: 500)
        searchRows = searchResults.playlists.map(SearchRow.playlist)
            + searchResults.artists.map(SearchRow.artist)
            + searchResults.albums.map(SearchRow.album)
            + searchResults.songs.map(SearchRow.song)
        positions["search"] = ListPosition()
    }

    /// Puts a search in the box and runs it, e.g. after picking an artist.
    private func showSearch(_ text: String) {
        searchInput.text = text
        searchEditing = false
        runSearch()
    }

    private func searchHeader(width: Int) -> String {
        let typed = " Search: " + searchInput.text + (searchEditing ? "▏" : "")
        let typedWidth = min(width, Text.width(typed))
        var out = Style.bold + Text.fit(typed, typedWidth)
        let summary: String
        if SearchQuery(searchInput.text).isEmpty {
            summary = "Type to find songs, artists, albums and playlists. artist: album: title: genre: year: look in one field."
        } else if searchResults.isEmpty {
            summary = "Nothing matches."
        } else {
            let shown = searchResults.songs.count
            let total = searchResults.songMatches
            if total == 1 {
                summary = "1 song"
            } else if shown < total {
                summary = "\(total) songs, first \(shown) shown"
            } else {
                summary = "\(total) songs"
            }
        }
        let rest = width - typedWidth
        if rest > 4 { out += Style.reset + Style.dim + Text.fit("   " + summary, rest) }
        return out
    }

    private func searchRow(_ index: Int, width: Int) -> (String, String) {
        guard searchRows.indices.contains(index) else { return ("  ", Text.fit("", width)) }
        let countWidth = 12
        switch searchRows[index] {
        case .playlist(let playlist):
            let mark = queue?.musicPlaylistID == playlist.id ? Style.green + "♪ " : "  "
            return (mark, Text.fit("Playlist  " + playlist.name, width - countWidth)
                + Text.right("\(playlist.songIDs.count) songs", countWidth))
        case .artist(let artist):
            return ("  ", Text.fit("Artist    " + artist.name, width - countWidth)
                + Text.right("\(artist.songCount) songs", countWidth))
        case .album(let album):
            return ("  ", Text.fit("Album     \(album.title) — \(album.artist)", width - countWidth)
                + Text.right("\(album.songCount) songs", countWidth))
        case .song(let song):
            return (marker(forTrack: song.id), songRow(song, width: width))
        }
    }

    private func activateSearchRow(_ index: Int) {
        guard searchRows.indices.contains(index) else { return }
        switch searchRows[index] {
        case .playlist(let playlist):
            openPlaylist = store.allPlaylists[playlist.id] ?? playlist
            tab = .playlists
        case .artist(let artist):
            showSearch(SearchQuery.filter(.artist, artist.name))
        case .album(let album):
            showSearch(SearchQuery.filter(.album, album.title) + " " + SearchQuery.filter(.artist, album.artist))
        case .song(let song):
            let songs = searchResults.songs
            guard let start = songs.firstIndex(where: { $0.id == song.id }) else { return }
            playQueue(PlayQueue(source: .search(query: searchInput.text), songIDs: songs.map(\.id), index: start))
        }
    }
}

// MARK: - Playlist editing

extension PlayerApp {
    /// The song the user is on: the selected row, or the playing song when
    /// the player bar has focus.
    private var selectedSong: Song? {
        if focus == .player { return state.trackID.flatMap { store.songsByID[$0] } }
        let selected = positions[listKey]?.selected ?? 0
        if let songs = currentSongs { return songs.indices.contains(selected) ? songs[selected] : nil }
        if tab == .search, searchRows.indices.contains(selected), case .song(let song) = searchRows[selected] {
            return song
        }
        return nil
    }

    private func startAddingToPlaylist() {
        guard let song = selectedSong else {
            showFlash("Pick a song first, then press a to add it to a playlist.")
            return
        }
        searchEditing = false
        picker = PlaylistPicker(songs: [song], choices: store.playlists.filter(\.isEditable))
    }

    private func handlePicker(_ key: Key) {
        guard var current = picker else { return }
        let page = max(1, contentHeight - 1)
        switch key {
        case .up, .char("k"): current.position.selected -= 1
        case .down, .char("j"): current.position.selected += 1
        case .pageUp: current.position.selected -= page
        case .pageDown: current.position.selected += page
        case .home, .char("g"): current.position.selected = 0
        case .end, .char("G"): current.position.selected = current.rowCount - 1
        case .escape, .backspace, .left, .char("q"):
            picker = nil
            return
        case .enter:
            if current.position.selected == 0 {
                newPlaylistName = LineInput()
            } else {
                let target = current.choices[current.position.selected - 1]
                picker = nil
                add(current.songs, to: target)
            }
            return
        default:
            return
        }
        current.position.selected = max(0, min(current.position.selected, current.rowCount - 1))
        picker = current
    }

    /// The playlist picker, in place of the list.
    private func drawPicker(width: Int, line: (Int, String) -> Void) {
        guard var current = picker else { return }
        if let name = newPlaylistName {
            line(2, Style.bold + Text.fit(" New playlist name: " + name.text + "▏", width))
        } else {
            let what = current.songs.count == 1 ? current.songs[0].title : "\(current.songs.count) songs"
            line(2, Style.bold + Text.fit(" Add \(what) to which playlist?", width))
        }
        var pos = current.position
        if pos.selected < pos.offset { pos.offset = pos.selected }
        if pos.selected >= pos.offset + contentHeight { pos.offset = pos.selected - contentHeight + 1 }
        pos.offset = max(0, min(pos.offset, current.rowCount - contentHeight))
        current.position = pos
        picker = current

        for r in 0..<contentHeight {
            let index = pos.offset + r
            guard index < current.rowCount else {
                line(3 + r, "")
                continue
            }
            let text: String
            if index == 0 {
                text = Text.fit("+ New playlist…", width - 3)
            } else {
                let playlist = current.choices[index - 1]
                text = Text.fit(playlist.name, width - 15) + Text.right("\(playlist.songIDs.count) songs", 12)
            }
            let highlight = index == pos.selected ? (newPlaylistName == nil ? Style.inverse : Style.bold) : ""
            line(3 + r, "   " + highlight + text)
        }
    }

    private func handleNewPlaylistName(_ key: Key) {
        guard var input = newPlaylistName else { return }
        switch input.handle(key) {
        case .changed, .ignored:
            newPlaylistName = input
        case .cancel:
            newPlaylistName = nil
        case .submit:
            let name = input.text.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else {
                showFlash("Type a name for the new playlist.")
                return
            }
            let songs = picker?.songs ?? []
            newPlaylistName = nil
            picker = nil
            createPlaylist(named: name, with: songs)
        }
    }

    private func createPlaylist(named name: String, with songs: [Song]) {
        do {
            let id = try editor.createPlaylist(named: name)
            try editor.appendSongs(songs.map(\.id), toPlaylist: id)
            let ids = (try? editor.songIDs(inPlaylist: id)) ?? songs.map(\.id)
            applyEdit(LibraryPlaylist(id: id, name: name, kind: "playlist", songIDs: ids))
            showFlash(songs.count == 1 ? "Made \(name) with \(songs[0].title)." : "Made \(name) with \(songs.count) songs.")
        } catch {
            showFlash("Couldn't make the playlist: \(error)")
        }
    }

    private func add(_ songs: [Song], to playlist: Playlist) {
        do {
            let current = try editor.songIDs(inPlaylist: playlist.id)
            let result = PlaylistEdits.adding(songs.map(\.id), to: current)
            guard result.ids.count > current.count else {
                showFlash(songs.count == 1
                    ? "\(songs[0].title) is already in \(playlist.name)."
                    : "Those songs are already in \(playlist.name).")
                return
            }
            try editor.setSongs(result.ids, inPlaylist: playlist.id)
            applyEdit(playlist.with(songIDs: (try? editor.songIDs(inPlaylist: playlist.id)) ?? result.ids))
            showFlash(songs.count == 1
                ? "Added \(songs[0].title) to \(playlist.name)."
                : "Added \(result.ids.count - current.count) songs to \(playlist.name).")
        } catch {
            showFlash("Couldn't change \(playlist.name): \(error)")
        }
    }

    /// Shows a playlist as lunoamp just left it in Music, without waiting
    /// for Music to save its library file.
    private func applyEdit(_ playlist: Playlist) {
        store.update(playlist)
        songCache[playlist.id] = nil
        if openPlaylist?.id == playlist.id { openPlaylist = playlist }
        if var q = queue, q.musicPlaylistID == playlist.id {
            let ids = store.songs(in: playlist).map(\.id)
            if let current = q.currentID, let index = ids.firstIndex(of: current) {
                q.index = index
            }
            q.source = .playlist(id: playlist.id, name: playlist.name)
            q.songIDs = ids
            queue = q
        }
    }

    private func askToRemoveSelectedSong() {
        guard let playlist = openPlaylist else { return }
        guard playlist.isEditable else {
            showFlash("\(playlist.name) is a \(playlist.kind) playlist, so its songs can't be changed here.")
            return
        }
        let row = positions[listKey]?.selected ?? 0
        let list = songs(of: playlist)
        guard list.indices.contains(row) else { return }
        pendingRemoval = PendingRemoval(playlist: playlist, row: row, song: list[row])
    }

    private func answerRemoval(_ key: Key) {
        guard let pending = pendingRemoval else { return }
        pendingRemoval = nil
        guard key == .char("y") || key == .char("Y") else {
            showFlash("Kept \(pending.song.title) in \(pending.playlist.name).")
            return
        }
        let playlist = pending.playlist
        do {
            let current = try editor.songIDs(inPlaylist: playlist.id)
            // The row's place in the playlist. Rows skip IDs the library
            // snapshot doesn't know, so count only the known ones.
            let known = playlist.songIDs.enumerated().filter { store.songsByID[$0.element] != nil }
            var position = known.indices.contains(pending.row) ? known[pending.row].offset + 1 : 0
            if !current.indices.contains(position - 1) || current[position - 1] != pending.song.id {
                // Music's playlist differs from the snapshot: use the song's first place.
                guard let index = current.firstIndex(of: pending.song.id) else {
                    applyEdit(playlist.with(songIDs: current))
                    showFlash("\(pending.song.title) is no longer in \(playlist.name).")
                    return
                }
                position = index + 1
            }
            let remaining = try PlaylistEdits.removing(positions: [position], from: current)
            try editor.setSongs(remaining, inPlaylist: playlist.id)
            applyEdit(playlist.with(songIDs: (try? editor.songIDs(inPlaylist: playlist.id)) ?? remaining))
            showFlash("Removed \(pending.song.title) from \(playlist.name). It's still in your library.")
        } catch {
            showFlash("Couldn't change \(playlist.name): \(error)")
        }
    }

    /// Saves the open playlist, or the selected one, as an M3U file in ~/Music/lunoamp.
    private func exportPlaylist() {
        let playlist: Playlist
        if let open = openPlaylist {
            playlist = store.allPlaylists[open.id] ?? open
        } else {
            let row = positions[listKey]?.selected ?? 0
            guard store.playlists.indices.contains(row) else { return }
            playlist = store.playlists[row]
        }
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Music", isDirectory: true)
            .appendingPathComponent("lunoamp", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let export = try PlaylistExport.make(playlist, songs: songs(of: playlist), format: .m3u8, exportedAt: Date())
            let fileName = PlaylistExport.fileName(for: playlist.name, format: .m3u8)
            try export.text.write(to: folder.appendingPathComponent(fileName), atomically: true, encoding: .utf8)
            var message = "Saved ~/Music/lunoamp/\(fileName) with \(export.songCount) songs."
            if !export.withoutFile.isEmpty {
                message += " \(export.withoutFile.count) have no file on this Mac (Apple Music or cloud only), so they are comments."
            }
            showFlash(message)
        } catch {
            showFlash("Couldn't export \(playlist.name): \(error.localizedDescription)")
        }
    }
}
