import Foundation

/// What the Music app is doing right now.
struct PlayerState {
    enum Status { case notRunning, stopped, playing, paused, other }

    var status: Status = .notRunning
    var trackID: String?
    var title = ""
    var artist = ""
    var album = ""
    var duration: Double = 0
    var position: Double = 0
    var playlistID: String?
    var playlistName: String?
    /// When `position` was read, so the progress bar can move between polls.
    var readAt = Date()

    func currentPosition(now: Date = Date()) -> Double {
        guard status == .playing else { return position }
        return min(duration, position + now.timeIntervalSince(readAt))
    }
}

/// Controls the Music app through AppleScript. Playback happens in Music
/// itself, so Apple Music streams and downloads play like any other song.
final class MusicController {
    /// Set when the last command failed, for the status line.
    private(set) var lastError: String?

    private static let separator = "\u{1F}"

    private lazy var stateScript: NSAppleScript? = {
        let script = NSAppleScript(source: """
        if application "Music" is not running then return "notrunning"
        set sep to character id 31
        tell application "Music"
            set out to (player state as text)
            try
                set t to current track
                set out to out & sep & (persistent ID of t) & sep & (name of t) & sep & (artist of t) ¬
                    & sep & (album of t) & sep & (duration of t as text) & sep & (player position as text)
            on error
                return out
            end try
            try
                set p to current playlist
                set out to out & sep & (persistent ID of p) & sep & (name of p)
            end try
            return out
        end tell
        """)
        _ = script?.compileAndReturnError(nil)
        return script
    }()

    func state() -> PlayerState {
        var result = PlayerState()
        guard let script = stateScript,
              let text = execute(script)?.stringValue else { return result }
        let parts = text.components(separatedBy: Self.separator)
        switch parts[0] {
        case "notrunning": result.status = .notRunning
        case "playing": result.status = .playing
        case "paused": result.status = .paused
        case "stopped": result.status = .stopped
        default: result.status = .other
        }
        if parts.count >= 7 {
            result.trackID = parts[1]
            result.title = parts[2]
            result.artist = parts[3]
            result.album = parts[4]
            result.duration = Self.number(parts[5])
            result.position = Self.number(parts[6])
        }
        if parts.count >= 9 {
            result.playlistID = parts[7]
            result.playlistName = parts[8]
        }
        result.readAt = Date()
        return result
    }

    func playPause() { run("tell application \"Music\" to playpause") }
    func next() { run("tell application \"Music\" to next track") }
    func previous() { run("tell application \"Music\" to previous track") }
    func restartSong() { run("tell application \"Music\" to set player position to 0") }

    /// Plays a song inside a playlist, so Music carries on through that playlist.
    func play(trackID: String, inPlaylist playlistID: String?) {
        let track = Self.hex(trackID)
        if let playlistID {
            let playlist = Self.hex(playlistID)
            run("""
            tell application "Music"
                set p to item 1 of (every playlist of source 1 whose persistent ID is "\(playlist)")
                play (item 1 of (every track of p whose persistent ID is "\(track)"))
            end tell
            """)
        } else {
            run("""
            tell application "Music"
                play (item 1 of (every track of library playlist 1 whose persistent ID is "\(track)"))
            end tell
            """)
        }
    }

    // MARK: - Helpers

    private func run(_ source: String) {
        guard let script = NSAppleScript(source: source) else { return }
        _ = execute(script)
    }

    private func execute(_ script: NSAppleScript) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let number = error[NSAppleScript.errorNumber] as? Int ?? 0
            if number == -1743 {
                lastError = "Not allowed to control Music. Allow your terminal under "
                    + "System Settings > Privacy & Security > Automation."
            } else {
                lastError = error[NSAppleScript.errorMessage] as? String ?? "Music didn't respond (error \(number))."
            }
            return nil
        }
        lastError = nil
        return result
    }

    /// Persistent IDs are hex; keep only hex digits so nothing else reaches the script.
    private static func hex(_ id: String) -> String {
        String(id.uppercased().filter { $0.isHexDigit })
    }

    /// AppleScript writes decimals with the system's separator, which may be a comma.
    private static func number(_ text: String) -> Double {
        Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
    }
}
