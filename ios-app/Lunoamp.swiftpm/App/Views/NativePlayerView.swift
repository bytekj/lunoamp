import SwiftUI
import UIKit
import LunoampKit

/// The plain screens: songs, playlists and search, with a mini player at the
/// bottom that opens the full player. Used until an HTML theme takes over,
/// and as the fallback when a theme can't load.
struct NativePlayerView: View {
    @ObservedObject var model: PlayerModel
    @State private var showingPlayer = false

    var body: some View {
        switch model.loadState {
        case .loading:
            ProgressView("Reading your Music library…")
        case .needsAccess(let access):
            AccessNeededView(access: access, model: model)
        case .empty:
            EmptyLibraryView(model: model)
        case .ready:
            tabs
        }
    }

    private var tabs: some View {
        TabView {
            NavigationStack {
                SongsScreen(model: model)
                    .miniPlayer(model: model, showingPlayer: $showingPlayer)
                    .themesButton()
            }
            .tabItem { Label("Songs", systemImage: "music.note") }

            NavigationStack {
                PlaylistsScreen(model: model)
                    .miniPlayer(model: model, showingPlayer: $showingPlayer)
                    .themesButton()
            }
            .tabItem { Label("Playlists", systemImage: "music.note.list") }

            NavigationStack {
                SearchScreen(model: model)
                    .miniPlayer(model: model, showingPlayer: $showingPlayer)
                    .themesButton()
            }
            .tabItem { Label("Search", systemImage: "magnifyingglass") }
        }
        .sheet(isPresented: $showingPlayer) {
            NowPlayingView(model: model)
        }
    }
}

// MARK: - Lists

struct SongsScreen: View {
    @ObservedObject var model: PlayerModel

    var body: some View {
        List {
            if model.source == .demo {
                Section {
                    Text("Demo songs. The simulator has no Music library, so lunoamp shows made-up songs and plays no sound.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                ForEach(Array(model.library.songs.enumerated()), id: \.element.id) { index, song in
                    Button { model.playAllSongs(from: index) } label: {
                        SongRow(song: song, isCurrent: model.playback.trackID == song.id)
                    }
                    .contextMenu {
                        Button { model.startRadio(from: song.id) } label: {
                            Label("Start radio from this song", systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                }
            } header: {
                Text("\(model.library.songs.count) songs")
            }
        }
        .listStyle(.plain)
        .navigationTitle("Songs")
    }
}

struct PlaylistsScreen: View {
    @ObservedObject var model: PlayerModel

    var body: some View {
        List(model.library.playlists) { playlist in
            NavigationLink {
                PlaylistScreen(model: model, playlist: playlist)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(playlist.name)
                    Text(playlistSubtitle(playlist))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if model.library.playlists.isEmpty {
                Text("No playlists in your library yet.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Playlists")
    }

    private func playlistSubtitle(_ playlist: LibraryPlaylist) -> String {
        let count = playlist.songIDs.count == 1 ? "1 song" : "\(playlist.songIDs.count) songs"
        return playlist.kind == "playlist" ? count : "\(count) · \(playlist.kind)"
    }
}

struct PlaylistScreen: View {
    @ObservedObject var model: PlayerModel
    let playlist: LibraryPlaylist

    var body: some View {
        let songs = model.library.songs(in: playlist)
        List {
            ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                Button { model.play(playlist, from: index) } label: {
                    SongRow(song: song, isCurrent: model.playback.trackID == song.id)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(playlist.name)
        .toolbar {
            Button { model.play(playlist, from: 0) } label: {
                Label("Play", systemImage: "play.fill")
            }
            .disabled(songs.isEmpty)
        }
    }
}

struct SearchScreen: View {
    @ObservedObject var model: PlayerModel

    var body: some View {
        List {
            let results = model.searchResults
            if !results.artists.isEmpty {
                Section("Artists") {
                    ForEach(results.artists, id: \.name) { artist in
                        Button { model.searchText = "artist:\"\(artist.name)\"" } label: {
                            LabeledContent(artist.name, value: "\(artist.songCount)")
                        }
                    }
                }
            }
            if !results.albums.isEmpty {
                Section("Albums") {
                    ForEach(Array(results.albums.enumerated()), id: \.offset) { _, album in
                        Button { model.searchText = "album:\"\(album.title)\"" } label: {
                            LabeledContent(album.title, value: album.artist)
                        }
                    }
                }
            }
            if !results.songs.isEmpty {
                Section(results.songMatches > results.songs.count
                        ? "Songs (first \(results.songs.count) of \(results.songMatches))"
                        : "Songs") {
                    ForEach(Array(results.songs.enumerated()), id: \.element.id) { index, song in
                        Button { model.playSearchResults(from: index) } label: {
                            SongRow(song: song, isCurrent: model.playback.trackID == song.id)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if model.searchText.isEmpty {
                Text("Search by title, artist, album or genre.\nTry artist:\"name\" or year:1975.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding()
            } else if model.searchResults.isEmpty {
                Text("Nothing matches \(model.searchText).")
                    .foregroundStyle(.secondary)
            }
        }
        .searchable(text: $model.searchText, prompt: "Songs, artists, albums")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .navigationTitle("Search")
    }
}

struct SongRow: View {
    let song: LibrarySong
    let isCurrent: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                    .lineLimit(1)
                Text(song.album.isEmpty ? song.artist : "\(song.artist) · \(song.album)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if isCurrent {
                Image(systemName: "speaker.wave.2.fill")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("Playing")
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Library states

struct AccessNeededView: View {
    let access: MediaLibraryReader.Access
    @ObservedObject var model: PlayerModel

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "music.note.house")
                .font(.system(size: 48))
            Text(access == .restricted
                 ? "This iPhone doesn't allow apps to read the Music library (Screen Time or a work profile)."
                 : "lunoamp needs permission to read your Music library. Turn on Media & Apple Music for lunoamp in Settings.")
                .multilineTextAlignment(.center)
            if access != .restricted {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            Button("Try again") { Task { await model.useIPhoneLibrary() } }
            Button("Use demo songs") { model.useDemo() }
        }
        .padding(32)
    }
}

struct EmptyLibraryView: View {
    @ObservedObject var model: PlayerModel

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "music.note")
                .font(.system(size: 48))
            Text("Your Music library has no songs on this iPhone yet. Add songs in the Music app, then come back.")
                .multilineTextAlignment(.center)
            Button("Check again") { Task { await model.useIPhoneLibrary() } }
            Button("Use demo songs") { model.useDemo() }
        }
        .padding(32)
    }
}
