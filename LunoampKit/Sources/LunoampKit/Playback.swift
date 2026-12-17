import Foundation

/// What the player is doing right now.
public struct PlaybackState: Equatable, Sendable {
    public enum Status: Equatable, Sendable { case notRunning, stopped, playing, paused, other }

    public var status: Status
    public var trackID: String?
    public var title: String
    public var artist: String
    public var album: String
    /// Seconds.
    public var duration: Double
    /// Seconds into the song when this state was read.
    public var position: Double
    public var playlistID: String?
    public var playlistName: String?
    /// When `position` was read, so a progress bar can move between reads.
    public var readAt: Date

    public init(
        status: Status = .notRunning, trackID: String? = nil,
        title: String = "", artist: String = "", album: String = "",
        duration: Double = 0, position: Double = 0,
        playlistID: String? = nil, playlistName: String? = nil, readAt: Date = Date()
    ) {
        self.status = status
        self.trackID = trackID
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.position = position
        self.playlistID = playlistID
        self.playlistName = playlistName
        self.readAt = readAt
    }

    /// The position now, counting time since it was read while playing.
    public func currentPosition(now: Date = Date()) -> Double {
        guard status == .playing else { return position }
        return min(duration, position + now.timeIntervalSince(readAt))
    }
}

/// Something that plays songs: the Music app through AppleScript on the Mac,
/// or MusicKit's player in an iPhone app.
public protocol PlaybackController: AnyObject {
    /// Set when the last command failed, for the status line.
    var lastError: String? { get }
    func state() -> PlaybackState
    func playPause()
    func next()
    func previous()
    func restartSong()
    /// Plays a song, inside a playlist when one is given, so the player
    /// carries on through that playlist.
    func play(trackID: String, inPlaylist playlistID: String?)
}
