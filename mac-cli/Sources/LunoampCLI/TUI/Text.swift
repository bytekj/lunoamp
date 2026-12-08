/// ANSI styles used by the player screens.
enum Style {
    static let reset = "\u{1B}[0m"
    static let bold = "\u{1B}[1m"
    static let dim = "\u{1B}[2m"
    static let inverse = "\u{1B}[7m"
    static let green = "\u{1B}[32m"
    static let yellow = "\u{1B}[33m"
    static let red = "\u{1B}[31m"
    static let cyan = "\u{1B}[36m"
    static let activeTab = "\u{1B}[1;30;46m"     // black on cyan
    static let playingBadge = "\u{1B}[1;30;42m"  // black on green
    static let pausedBadge = "\u{1B}[1;30;43m"   // black on yellow
    static let stoppedBadge = "\u{1B}[1;37;41m"  // white on red
    static let idleBadge = "\u{1B}[1;37;100m"    // white on grey
}

/// Width-aware text helpers, so wide characters (CJK, emoji) don't break columns.
enum Text {
    static func width(_ s: String) -> Int {
        s.reduce(0) { $0 + width(of: $1) }
    }

    static func width(of ch: Character) -> Int {
        var w = 0
        for scalar in ch.unicodeScalars {
            w = max(w, width(of: scalar.value))
        }
        return w
    }

    private static func width(of v: UInt32) -> Int {
        switch v {
        case 0x0300...0x036F, 0x200B...0x200F, 0xFE00...0xFE0F: return 0
        case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF,
             0xFE30...0xFE4F, 0xFF00...0xFF60, 0xFFE0...0xFFE6,
             0x1F300...0x1FAFF, 0x20000...0x3FFFD: return 2
        default: return 1
        }
    }

    /// Cuts or pads `s` to exactly `columns` wide, ending in "…" when cut.
    static func fit(_ s: String, _ columns: Int) -> String {
        guard columns > 0 else { return "" }
        let clean = String(s.map { $0.isNewline || $0 == "\t" ? " " : $0 })
        if width(clean) <= columns {
            return clean + String(repeating: " ", count: columns - width(clean))
        }
        var out = ""
        var used = 0
        for ch in clean {
            let w = width(of: ch)
            if used + w > columns - 1 { break }
            out.append(ch)
            used += w
        }
        return out + "…" + String(repeating: " ", count: columns - 1 - used)
    }

    /// Right-aligns `s` in `columns`.
    static func right(_ s: String, _ columns: Int) -> String {
        let w = width(s)
        return w >= columns ? fit(s, columns) : String(repeating: " ", count: columns - w) + s
    }

    static func time(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds : 0))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        let ss = s < 10 ? "0\(s)" : "\(s)"
        if h > 0 { return "\(h):\(m < 10 ? "0\(m)" : "\(m)"):\(ss)" }
        return "\(m):\(ss)"
    }
}
