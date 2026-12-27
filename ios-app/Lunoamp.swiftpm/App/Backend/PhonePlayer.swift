import Foundation
import LunoampKit

/// A player on the iPhone. On top of LunoampKit's `PlaybackController` it
/// takes a whole queue at once, so the system player's own next and previous
/// (Control Centre, headphones, the Lock Screen) stay inside lunoamp's queue,
/// and it can seek.
protocol PhonePlayer: PlaybackController {
    /// Plays these songs in order, starting with the one at `index`.
    func play(songIDs: [String], startingAt index: Int)
    /// Moves to this many seconds into the current song.
    func seek(to seconds: Double)
}

/// Where the app's songs come from.
enum MusicSource: Equatable {
    /// The Music library on this iPhone, through Apple's MediaPlayer framework.
    case iPhoneLibrary
    /// Made-up songs and a pretend player: the simulator has no Music
    /// library, and this lets themes be tried without one.
    case demo
}
