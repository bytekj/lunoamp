import Foundation

/// Left and right channel LED meters.
///
/// The levels are simulated: macOS gives a command line tool no simple way to
/// read the Music app's audio. The animation is driven by the song's play
/// position (a beat at a per-song tempo, plus random movement), so it moves
/// with playback, freezes its beat on pause and falls to zero when stopped.
struct LevelMeter {
    private(set) var levels: [Double] = [0, 0]
    private var peaks: [Double] = [0, 0]
    private var peakAge: [Double] = [0, 0]
    private var lastUpdate = Date()

    var isActive: Bool { levels.contains { $0 > 0.01 } || peaks.contains { $0 > 0.01 } }

    mutating func update(playing: Bool, position: Double, trackID: String?) {
        let now = Date()
        let dt = min(0.25, now.timeIntervalSince(lastUpdate))
        lastUpdate = now

        // A steady tempo per song, 90–139 BPM, from its ID.
        let seed = (trackID ?? "").unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        let bpm = 90 + Double(seed % 50)
        let beat = position * bpm / 60
        let pulse = exp(-(beat - floor(beat)) * 5)

        for ch in 0..<2 {
            var target = 0.0
            if playing {
                let sway = 0.08 * sin(position * (ch == 0 ? 1.3 : 1.7))
                let jitter = Double.random(in: -0.12...0.12)
                target = min(1, max(0, 0.42 + 0.42 * pulse + sway + jitter))
            }
            // Fast rise, slower fall, like a real meter.
            let speed = target > levels[ch] ? 25.0 : 6.0
            levels[ch] += (target - levels[ch]) * min(1, dt * speed)

            if levels[ch] >= peaks[ch] {
                peaks[ch] = levels[ch]
                peakAge[ch] = 0
            } else {
                peakAge[ch] += dt
                if peakAge[ch] > 0.8 { peaks[ch] = max(levels[ch], peaks[ch] - dt * 0.7) }
            }
        }
    }

    /// One meter line: label, then a row of LEDs, green → yellow → red,
    /// with a held peak LED.
    func line(channel: Int, width: Int) -> String {
        let label = channel == 0 ? " L " : " R "
        let count = max(0, width - Text.width(label) - 1)
        guard count > 0 else { return "" }
        let lit = Int((levels[channel] * Double(count)).rounded())
        let peak = Int((peaks[channel] * Double(count)).rounded()) - 1

        var out = Style.bold + label + Style.reset
        var current = ""
        for i in 0..<count {
            let color: String
            if Double(i) < Double(count) * 0.65 {
                color = Style.green
            } else if Double(i) < Double(count) * 0.85 {
                color = Style.yellow
            } else {
                color = Style.red
            }
            let on = i < lit || (i == peak && peak > 0)
            let style = (on ? Style.bold : Style.dim) + color
            if style != current {
                out += Style.reset + style
                current = style
            }
            out += on ? "▮" : "▯"
        }
        return out
    }
}
