import Foundation

/// The full screen player: tabs along the top, a list in the middle and the
/// player bar at the bottom. Playback itself runs in the Music app.
final class PlayerApp {
    enum Tab: Int, CaseIterable {
        case nowPlaying, playlists, songs, library

        var title: String {
            switch self {
            case .nowPlaying: return "Now Playing"
            case .playlists: return "Playlists"
            case .songs: return "Songs"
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
    private let terminal = Terminal()

    private var tab: Tab = .nowPlaying
    private var focus: Focus = .content
    private var positions: [String: ListPosition] = [:]
    private var openPlaylist: Playlist?
    private var state = PlayerState()
    private var lastPoll = Date.distantPast
    private var running = true
    /// Keep the Now Playing list on the song that is playing, until the user moves.
    private var followPlaying = true
    private var contentHeight = 10
    private var songCache: [String: [Song]] = [:]
    private var meter = LevelMeter()

    init(store: LibraryStore, music: MusicController) {
        self.store = store
        self.music = music
    }

    func run() {
        terminal.start()
        defer { terminal.stop() }
        while running {
            if Date().timeIntervalSince(lastPoll) >= 1 { refresh() }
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

    // MARK: - State

    private func refresh() {
        let previousTrack = state.trackID
        state = music.state()
        lastPoll = Date()
        if state.trackID != previousTrack { followPlaying = true }
    }

    /// Ask for fresh player state on the next loop, right after a command.
    private func commandSent() {
        lastPoll = .distantPast
    }

    private func songs(of playlist: Playlist) -> [Song] {
        if let cached = songCache[playlist.id] { return cached }
        let list = store.songs(in: playlist)
        songCache[playlist.id] = list
        return list
    }

    private var playingPlaylist: Playlist? {
        state.playlistID.flatMap { store.allPlaylists[$0] }
    }

    /// The songs shown in the current list, or nil when it isn't a song list.
    private var currentSongs: [Song]? {
        switch tab {
        case .nowPlaying: return playingPlaylist.map(songs(of:))
        case .playlists: return openPlaylist.map(songs(of:))
        case .songs: return store.songs
        case .library: return nil
        }
    }

    private var listKey: String {
        switch tab {
        case .nowPlaying: return "now:\(state.playlistID ?? "")"
        case .playlists: return openPlaylist.map { "playlist:\($0.id)" } ?? "playlists"
        case .songs: return "songs"
        case .library: return "library"
        }
    }

    private var listCount: Int {
        if let songs = currentSongs { return songs.count }
        switch tab {
        case .playlists: return store.playlists.count
        case .library: return store.reportLines.count
        default: return 0
        }
    }

    private var isSelectable: Bool { tab != .library }

    private var header: String {
        switch tab {
        case .nowPlaying:
            if let playlist = playingPlaylist {
                return "Playlist: \(playlist.name) · \(songs(of: playlist).count) songs"
            }
            switch state.status {
            case .notRunning: return "Music isn't open. Pick a song in Playlists or Songs to start."
            case .stopped: return "Nothing playing. Pick a song in Playlists or Songs."
            default: return "Playing from outside your playlists"
            }
        case .playlists:
            if let playlist = openPlaylist {
                return "‹ \(playlist.name) · \(songs(of: playlist).count) songs   (Esc to go back)"
            }
            return "\(store.playlists.count) playlists   (Enter to open)"
        case .songs:
            return "\(store.songs.count) songs"
        case .library:
            return "Library report"
        }
    }

    // MARK: - Keys

    private func handle(_ key: Key) {
        switch key {
        case .ctrlC, .char("q"):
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
        case .char(" "):
            music.playPause()
            commandSent()
            return
        case .char("n"):
            music.next()
            commandSent()
            return
        case .char("p"):
            music.previous()
            commandSent()
            return
        case .char(let c) where c >= "1" && c <= "4":
            if let number = Int(String(c)), let target = Tab(rawValue: number - 1) {
                tab = target
                focus = .content
            }
            return
        default:
            break
        }

        if focus == .player {
            switch key {
            case .left: music.previous(); commandSent()
            case .right: music.next(); commandSent()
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
        case .escape, .backspace, .left:
            if tab == .playlists, openPlaylist != nil {
                openPlaylist = nil
                return
            }
        default:
            break
        }
        if tab == .nowPlaying { followPlaying = false }
        pos.selected = max(0, min(pos.selected, count - 1))
        positions[key0] = pos
    }

    private func switchTab(by step: Int) {
        let all = Tab.allCases.count
        tab = Tab(rawValue: (tab.rawValue + step + all) % all) ?? .nowPlaying
        focus = .content
    }

    private func activate(_ index: Int) {
        switch tab {
        case .nowPlaying:
            if let playlist = playingPlaylist, index < songs(of: playlist).count {
                music.play(trackID: songs(of: playlist)[index].id, inPlaylist: playlist.id)
                commandSent()
            }
        case .playlists:
            if let playlist = openPlaylist {
                let list = songs(of: playlist)
                guard index < list.count else { return }
                music.play(trackID: list[index].id, inPlaylist: playlist.id)
                commandSent()
            } else if index < store.playlists.count {
                openPlaylist = store.playlists[index]
            }
        case .songs:
            guard index < store.songs.count else { return }
            music.play(trackID: store.songs[index].id, inPlaylist: nil)
            commandSent()
        case .library:
            break
        }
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

        guard rows >= 10, width >= 40 else {
            out = "\u{1B}[2J"
            line(1, "Make the window bigger (at least 41×10).")
            terminal.output(out)
            return
        }

        contentHeight = rows - 8
        line(1, tabBar(width: width))
        line(2, Style.dim + Text.fit(" " + header, width))

        let key0 = listKey
        var pos = positions[key0] ?? ListPosition()
        let count = listCount
        if tab == .nowPlaying, followPlaying,
           let songs = currentSongs, let index = songs.firstIndex(where: { $0.id == state.trackID }) {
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

        for r in 0..<contentHeight {
            let index = pos.offset + r
            guard index < count else {
                line(3 + r, count == 0 && r == 0 ? Style.dim + "   Nothing here yet." : "")
                continue
            }
            let (marker, text) = row(index, width: width - 3)
            let selected = isSelectable && index == pos.selected
            let highlight = selected ? (focus == .content ? Style.inverse : Style.bold) : ""
            line(3 + r, " " + marker + Style.reset + highlight + text)
        }

        line(rows - 5, meter.line(channel: 0, width: width))
        line(rows - 4, meter.line(channel: 1, width: width))
        line(rows - 3, separator(width: width))
        line(rows - 2, nowPlayingLine(width: width))
        line(rows - 1, progressLine(width: width))
        line(rows, helpLine(width: width))
        terminal.output(out)
    }

    private func tabBar(width: Int) -> String {
        var out = Style.bold + Style.cyan + " lunoamp " + Style.reset
        var used = 9
        for t in Tab.allCases {
            let label = " \(t.rawValue + 1) \(t.title) "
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
            let isPlaying = playlist.id == state.playlistID && state.status != .notRunning
            let mark = isPlaying ? Style.green + "♪ " : "  "
            let kind = playlist.kind == "playlist" ? "" : "  [\(playlist.kind)]"
            let right = "\(songs(of: playlist).count) songs"
            return (mark, Text.fit(playlist.name + kind, width - 12) + Text.right(right, 12))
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
        let (badgeStyle, badgeText) = badge
        let rest = width - Text.width(badgeText) - 2
        var info = state.trackID == nil ? "No song" : state.title
        if !state.artist.isEmpty { info += " — " + state.artist }
        if !state.album.isEmpty { info += " · " + state.album }

        var playlistPart = ""
        var infoWidth = rest
        if let name = state.playlistName, state.trackID != nil {
            let w = min(30, rest / 3)
            playlistPart = Style.reset + Style.dim + Text.right("♪ " + name, w)
            infoWidth = rest - w
        }
        return " " + badgeStyle + badgeText + Style.reset + " " + Style.bold + Text.fit(info, infoWidth) + playlistPart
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

    private func helpLine(width: Int) -> String {
        if let error = music.lastError {
            return Style.red + Text.fit(" " + error, width)
        }
        let help: String
        if focus == .player {
            help = " ←/→ previous/next   space or ⏎ play/pause   ↑ or esc back to list   q quit"
        } else {
            help = " ⌘/⌥ ←→ tabs   ⌘/⌥ ↑ now playing   ⌘/⌥ ↓ player   ⏎ play/open   space play/pause   n/p next/prev   q quit"
        }
        return Style.dim + Text.fit(help, width)
    }
}
