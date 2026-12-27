import Foundation
import Combine
import MediaPlayer
import LunoampKit

/// Everything the screens show and do, in one place: the library, the queue,
/// the player's state and search. The native screens read it directly; an
/// HTML theme reads it through `messages` and drives it with `perform(_:)`,
/// using the shapes in LunoampKit's ThemeBridge.
@MainActor
final class PlayerModel: ObservableObject {
    enum LoadState: Equatable {
        case loading
        case ready
        /// No permission to read the Music library.
        case needsAccess(MediaLibraryReader.Access)
        /// Allowed, but the library has no songs.
        case empty
    }

    @Published private(set) var source: MusicSource = .demo
    @Published private(set) var loadState: LoadState = .loading
    @Published private(set) var library = InMemorySongLibrary(songs: [])
    @Published private(set) var playback = PlaybackState()
    @Published private(set) var queue: PlayQueue?
    @Published private(set) var lastError: String?
    @Published private(set) var searchResults = SearchResults()
    @Published var searchText = "" {
        didSet { runSearch() }
    }

    /// Every message an HTML theme should get, as they happen: the library
    /// when it loads or changes, search results, and the player's state when
    /// it changes and about once a second while playing.
    let messages = PassthroughSubject<ThemeMessage, Never>()

    private var player: PhonePlayer?
    private var search: LibrarySearch<InMemorySongLibrary>?
    private var timer: AnyCancellable?
    private var libraryChanges: NSObjectProtocol?
    private var lastSentState: ThemeState?
    private var lastSentAt = Date.distantPast

    // MARK: - Starting

    /// Loads the iPhone's Music library (asking permission the first time),
    /// or the demo library in the simulator, then keeps the state fresh.
    func start() async {
        #if targetEnvironment(simulator)
        useDemo()
        #else
        await useIPhoneLibrary()
        #endif
        startTimer()
    }

    func useIPhoneLibrary() async {
        loadState = .loading
        let access = await MediaLibraryReader.requestAccess()
        guard access == .allowed else {
            loadState = .needsAccess(access)
            return
        }
        await reloadIPhoneLibrary()
        watchLibraryChanges()
    }

    /// Switches to the made-up library and pretend player.
    func useDemo() {
        let demo = DemoLibrary.make()
        install(library: demo, player: DemoPlayer(library: demo), source: .demo, keepQueue: false)
        loadState = .ready
    }

    private func reloadIPhoneLibrary() async {
        let snapshot = await Task.detached(priority: .userInitiated) {
            MediaLibraryReader.read()
        }.value
        if source == .iPhoneLibrary, let current = player as? SystemMusicPlayer {
            current.update(snapshot)
            install(library: snapshot.library, player: current, source: .iPhoneLibrary, keepQueue: true)
        } else {
            install(library: snapshot.library, player: SystemMusicPlayer(snapshot: snapshot),
                    source: .iPhoneLibrary, keepQueue: false)
        }
        loadState = snapshot.library.songs.isEmpty ? .empty : .ready
    }

    /// Reads the library again when songs or playlists change, e.g. after
    /// the user adds songs in the Music app.
    private func watchLibraryChanges() {
        guard libraryChanges == nil else { return }
        MPMediaLibrary.default().beginGeneratingLibraryChangeNotifications()
        libraryChanges = NotificationCenter.default.addObserver(
            forName: .MPMediaLibraryDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.source == .iPhoneLibrary else { return }
                await self.reloadIPhoneLibrary()
            }
        }
    }

    private func install(library: InMemorySongLibrary, player: PhonePlayer, source: MusicSource, keepQueue: Bool) {
        self.library = library
        self.player = player
        self.source = source
        search = LibrarySearch(library: library)
        if !keepQueue { queue = nil }
        messages.send(.library(ThemeLibrary(library)))
        runSearch()
        refresh(force: true)
    }

    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.publish(every: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.refresh() }
            }
    }

    // MARK: - Playing

    /// Plays these songs as lunoamp's queue, starting at `index`.
    func play(songIDs: [String], from index: Int, source queueSource: PlayQueue.Source) {
        guard let player, !songIDs.isEmpty else { return }
        let start = min(max(0, index), songIDs.count - 1)
        queue = PlayQueue(source: queueSource, songIDs: songIDs, index: start)
        player.play(songIDs: songIDs, startingAt: start)
        refresh(force: true)
    }

    func playAllSongs(from index: Int) {
        play(songIDs: library.songs.map(\.id), from: index, source: .songs)
    }

    func play(_ playlist: LibraryPlaylist, from index: Int) {
        play(songIDs: playlist.songIDs, from: index, source: .playlist(id: playlist.id, name: playlist.name))
    }

    func playSearchResults(from index: Int) {
        play(songIDs: searchResults.songs.map(\.id), from: index, source: .search(query: searchText))
    }

    /// A radio made from the library: songs like this one (or the one playing).
    func startRadio(from songID: String? = nil) {
        guard let seedID = songID ?? playback.trackID else { return }
        let seed = library.songsByID[seedID]
        let title = seed?.title ?? playback.title
        let picks = RadioBuilder.songs(
            seedID: seedID, seedTitle: title, seedArtist: seed?.artist ?? playback.artist,
            from: library, excluding: [seedID]
        )
        play(songIDs: [seedID] + picks.map(\.id), from: 0, source: .radio(seed: title))
    }

    func playPause() { send { $0.playPause() } }
    func next() { send { $0.next() } }
    func previous() { send { $0.previous() } }
    func restartSong() { send { $0.restartSong() } }
    func seek(to seconds: Double) { send { $0.seek(to: seconds) } }

    private func send(_ action: (PhonePlayer) -> Void) {
        guard let player else { return }
        action(player)
        refresh(force: true)
    }

    // MARK: - Search

    private func runSearch() {
        guard let search else { return }
        let results = search.search(searchText, limit: 200)
        searchResults = results
        messages.send(.search(ThemeSearchResults(text: searchText, results: results)))
    }

    // MARK: - State

    /// Reads the player and updates the queue, the screens and any theme.
    private func refresh(force: Bool = false) {
        guard let player else { return }
        let state = player.state()
        followQueue(state)
        playback = state
        lastError = player.lastError

        let themeState = self.themeState()
        let now = Date()
        let changed = lastSentState.map { !Self.sameApartFromTime($0, themeState) } ?? true
        let due = state.status == .playing && now.timeIntervalSince(lastSentAt) >= 1
        if force || changed || due {
            messages.send(.state(themeState))
            lastSentState = themeState
            lastSentAt = now
        }
    }

    /// Keeps the queue's position on the song the player moved to by itself
    /// (end of a song, Control Centre, headphones), and drops the queue when
    /// something outside lunoamp started other music.
    private func followQueue(_ state: PlaybackState) {
        guard var current = queue, let trackID = state.trackID, trackID != current.currentID else { return }
        if let index = current.songIDs.firstIndex(of: trackID) {
            current.index = index
            queue = current
        } else {
            queue = nil
        }
    }

    private static func sameApartFromTime(_ a: ThemeState, _ b: ThemeState) -> Bool {
        var a = a, b = b
        a.position = 0
        a.positionAt = 0
        b.position = 0
        b.positionAt = 0
        return a == b
    }

    // MARK: - Themes

    /// The player's state as a theme gets it.
    func themeState() -> ThemeState {
        ThemeState(playback: playback, queue: queue, error: lastError)
    }

    /// Does what a theme asked for.
    func perform(_ command: ThemeCommand) {
        switch command {
        case .playPause: playPause()
        case .play: if playback.status != .playing { playPause() }
        case .pause: if playback.status == .playing { playPause() }
        case .next: next()
        case .previous: previous()
        case .restart: restartSong()
        case .seek(let seconds): seek(to: seconds)
        case .playSongs(let ids, let index, let commandSource):
            let queueSource: PlayQueue.Source
            switch commandSource {
            case .songs:
                queueSource = .songs
            case .playlist(let id):
                queueSource = .playlist(id: id, name: library.allPlaylists[id]?.name ?? "Playlist")
            case .search(let query):
                queueSource = .search(query: query)
            case .radio:
                let seedID = ids.indices.contains(index) ? ids[index] : ids.first
                queueSource = .radio(seed: seedID.flatMap { library.songsByID[$0]?.title } ?? "")
            }
            play(songIDs: ids, from: index, source: queueSource)
        case .startRadio(let songID): startRadio(from: songID)
        case .search(let text): searchText = text
        case .requestState: refresh(force: true)
        case .requestLibrary: messages.send(.library(ThemeLibrary(library)))
        }
    }

    /// Everything a theme needs when it first loads.
    func messagesForNewTheme() -> [ThemeMessage] {
        [.library(ThemeLibrary(library)),
         .search(ThemeSearchResults(text: searchText, results: searchResults)),
         .state(themeState())]
    }
}
