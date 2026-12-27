import Foundation
import MediaPlayer
import LunoampKit

/// Plays through the iPhone's Music app, like the Mac player plays through
/// Music on the Mac: songs keep playing when lunoamp is closed, and Control
/// Centre, the Lock Screen and headphones control them too.
///
/// Uses MediaPlayer's `systemMusicPlayer`, so no paid Apple Developer
/// account is needed. Call it from the main thread.
final class SystemMusicPlayer: PhonePlayer {
    private(set) var lastError: String?
    private let player = MPMusicPlayerController.systemMusicPlayer
    private var snapshot: MediaLibraryReader.Snapshot

    init(snapshot: MediaLibraryReader.Snapshot) {
        self.snapshot = snapshot
    }

    /// Uses a newer read of the library, e.g. after the user added songs.
    func update(_ snapshot: MediaLibraryReader.Snapshot) {
        self.snapshot = snapshot
    }

    func state() -> PlaybackState {
        var state = PlaybackState(readAt: Date())
        switch player.playbackState {
        case .playing: state.status = .playing
        case .paused: state.status = .paused
        case .stopped: state.status = .stopped
        case .interrupted, .seekingForward, .seekingBackward: state.status = .other
        @unknown default: state.status = .other
        }
        if let item = player.nowPlayingItem {
            state.trackID = MediaLibraryReader.hex(item.persistentID)
            state.title = item.title ?? ""
            state.artist = item.artist ?? ""
            state.album = item.albumTitle ?? ""
            state.duration = item.playbackDuration
        }
        let position = player.currentPlaybackTime
        state.position = position.isFinite ? max(0, position) : 0
        return state
    }

    func playPause() {
        lastError = nil
        if player.playbackState == .playing {
            player.pause()
        } else {
            player.play()
        }
    }

    func next() {
        lastError = nil
        player.skipToNextItem()
    }

    func previous() {
        lastError = nil
        player.skipToPreviousItem()
    }

    func restartSong() {
        lastError = nil
        player.skipToBeginning()
    }

    func seek(to seconds: Double) {
        lastError = nil
        player.currentPlaybackTime = max(0, seconds)
    }

    func play(trackID: String, inPlaylist playlistID: String?) {
        if let playlistID, let items = snapshot.playlistItems[playlistID] {
            let ids = items.map { MediaLibraryReader.hex($0.persistentID) }
            play(songIDs: ids, startingAt: ids.firstIndex(of: trackID) ?? 0)
        } else {
            play(songIDs: [trackID], startingAt: 0)
        }
    }

    func play(songIDs: [String], startingAt index: Int) {
        lastError = nil
        let wanted = songIDs.indices.contains(index) ? songIDs[index] : nil
        let items = songIDs.compactMap { snapshot.items[$0] }
        guard !items.isEmpty else {
            lastError = "Those songs aren't in the Music library any more."
            return
        }
        player.setQueue(with: MPMediaItemCollection(items: items))
        if let wanted, let item = snapshot.items[wanted] {
            player.nowPlayingItem = item
        }
        player.play()
    }
}
