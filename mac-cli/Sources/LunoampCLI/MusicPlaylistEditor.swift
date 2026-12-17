import Foundation
import LunoampKit

/// Changes the Music app's playlists through AppleScript. This is the Mac's
/// `PlaylistEditor`; iTunesLibrary, which lunoamp reads the library with, is
/// read only.
///
/// Each change runs straight away in Music. Removing songs from a playlist
/// leaves them in the library, and deleting a playlist leaves its songs.
final class MusicPlaylistEditor: PlaylistEditor {
    func songIDs(inPlaylist id: String) throws -> [String] {
        let text = try AppleScript.run("""
        tell application "Music"
            \(Self.findPlaylist(id))
            set ids to persistent ID of every track of p
        end tell
        set AppleScript's text item delimiters to character id 31
        set out to ids as text
        set AppleScript's text item delimiters to ""
        return out
        """).stringValue ?? ""
        return text.components(separatedBy: "\u{1F}").filter { !$0.isEmpty }
    }

    func createPlaylist(named name: String) throws -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw PlaylistEditError.emptyName }
        let id = try AppleScript.run("""
        tell application "Music"
            set p to make new user playlist with properties {name:\(AppleScript.quote(clean))}
            return persistent ID of p
        end tell
        """).stringValue ?? ""
        guard !id.isEmpty else { throw PlaylistEditError.player("Music made the playlist but didn't say its ID.") }
        return id
    }

    func renamePlaylist(id: String, to name: String) throws {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw PlaylistEditError.emptyName }
        try AppleScript.run("""
        tell application "Music"
            \(Self.findPlaylist(id))
            set name of p to \(AppleScript.quote(clean))
        end tell
        """)
    }

    func deletePlaylist(id: String) throws {
        try AppleScript.run("""
        tell application "Music"
            \(Self.findPlaylist(id))
            delete p
        end tell
        """)
    }

    func appendSongs(_ songIDs: [String], toPlaylist id: String) throws {
        guard !songIDs.isEmpty else { return }
        // Music adds each song at the end. The songs are found by ID in the
        // whole library, so Apple Music songs you added to your library work too.
        let list = songIDs.map { "\"\(Self.hex($0))\"" }.joined(separator: ", ")
        try AppleScript.run("""
        tell application "Music"
            \(Self.findPlaylist(id))
            set lib to library playlist 1
            repeat with theID in {\(list)}
                set wanted to contents of theID
                set matches to (every track of lib whose persistent ID is wanted)
                if (count of matches) is 0 then error "Song " & wanted & " is no longer in your library." number 1002
                duplicate (item 1 of matches) to p
            end repeat
        end tell
        """)
    }

    func removeSongs(atPositions positions: [Int], fromPlaylist id: String) throws {
        // Highest first, so removing one doesn't move the others.
        let ordered = Set(positions).sorted(by: >)
        guard !ordered.isEmpty else { return }
        if let bad = ordered.first(where: { $0 < 1 }) {
            throw PlaylistEditError.positionOutOfRange(bad, count: 0)
        }
        let deletes = ordered.map { "delete track \($0) of p" }.joined(separator: "\n    ")
        try AppleScript.run("""
        tell application "Music"
            \(Self.findPlaylist(id))
            \(deletes)
        end tell
        """)
    }

    /// True when Music is open. Asking doesn't open it.
    static func isMusicRunning() -> Bool {
        (try? AppleScript.run("return application \"Music\" is running").booleanValue) ?? false
    }

    /// AppleScript lines that set `p` to the user playlist with this ID, or
    /// stop with a clear message when it is gone.
    private static func findPlaylist(_ id: String) -> String {
        """
        set found to (every user playlist of source 1 whose persistent ID is "\(hex(id))")
            if (count of found) is 0 then error "That playlist is no longer in Music." number 1001
            set p to item 1 of found
        """
    }

    /// Persistent IDs are hex; keep only hex digits so nothing else reaches the script.
    private static func hex(_ id: String) -> String {
        String(id.uppercased().filter { $0.isHexDigit })
    }
}

/// Runs AppleScript and turns its errors into messages people can act on.
enum AppleScript {
    @discardableResult
    static func run(_ source: String) throws -> NSAppleEventDescriptor {
        guard let script = NSAppleScript(source: source) else {
            throw PlaylistEditError.player("Couldn't prepare the AppleScript for Music.")
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let number = error[NSAppleScript.errorNumber] as? Int ?? 0
            if number == -1743 {
                throw PlaylistEditError.player("Not allowed to control Music. Allow your terminal under "
                    + "System Settings > Privacy & Security > Automation.")
            }
            let message = error[NSAppleScript.errorMessage] as? String ?? "Music didn't respond (error \(number))."
            throw PlaylistEditError.player(message)
        }
        return result
    }

    /// A string literal for AppleScript, with quotes and backslashes escaped
    /// and line breaks turned into spaces.
    static func quote(_ text: String) -> String {
        var out = "\""
        for ch in text {
            switch ch {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case _ where ch.isNewline: out += " "
            default: out.append(ch)
            }
        }
        return out + "\""
    }
}
