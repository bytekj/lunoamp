/// A key press, decoded from the bytes a terminal sends.
enum Key: Equatable {
    case up, down, left, right
    case pageUp, pageDown, home, end
    /// Arrow pressed with a modifier: Cmd where the terminal passes it on,
    /// otherwise Option or Ctrl. These drive navigation between screens.
    case navUp, navDown, navLeft, navRight
    case enter, escape, backspace, tab, backTab
    case ctrlC
    case char(Character)
    /// Option + a letter, e.g. Option+R for radio.
    case alt(Character)
}

enum KeyParser {
    static func parse(_ bytes: [UInt8]) -> [Key] {
        var keys: [Key] = []
        var i = 0
        while i < bytes.count {
            let (key, length) = parseOne(bytes, at: i)
            if let key { keys.append(key) }
            i += max(length, 1)
        }
        return keys
    }

    private static func parseOne(_ b: [UInt8], at i: Int) -> (Key?, Int) {
        switch b[i] {
        case 0x1B:
            return parseEscape(b, at: i)
        case 13, 10:
            return (.enter, 1)
        case 9:
            return (.tab, 1)
        case 127, 8:
            return (.backspace, 1)
        case 3:
            return (.ctrlC, 1)
        case 0x20...0x7E:
            return (.char(Character(UnicodeScalar(b[i]))), 1)
        case 0xC2 where i + 1 < b.count && b[i + 1] == 0xAE:
            // "®": what macOS Terminal types for Option+R by default.
            return (.alt("r"), 2)
        case 0xC0...0xF7:
            // UTF-8 multi-byte character.
            let length = b[i] >= 0xF0 ? 4 : b[i] >= 0xE0 ? 3 : 2
            guard i + length <= b.count,
                  let ch = String(decoding: b[i..<(i + length)], as: UTF8.self).first
            else { return (nil, 1) }
            return (.char(ch), length)
        default:
            return (nil, 1)
        }
    }

    private static func parseEscape(_ b: [UInt8], at i: Int) -> (Key?, Int) {
        guard i + 1 < b.count else { return (.escape, 1) }
        let next = b[i + 1]

        // ESC ESC [ D: Option/Meta + arrow in terminals that prefix with ESC.
        if next == 0x1B {
            let (inner, length) = parseEscape(b, at: i + 1)
            return (inner.map(navigational) ?? .escape, 1 + length)
        }
        // ESC b / ESC f: Option+Left/Right in macOS Terminal.
        if next == UInt8(ascii: "b") { return (.navLeft, 2) }
        if next == UInt8(ascii: "f") { return (.navRight, 2) }

        guard next == UInt8(ascii: "[") || next == UInt8(ascii: "O") else {
            // ESC + key: Option + key in terminals set to "Option as Meta/Esc+".
            if (0x21...0x7E).contains(next) {
                return (.alt(Character(UnicodeScalar(next)).lowercased().first ?? "?"), 2)
            }
            return (nil, 2)
        }

        // Control sequence: parameter bytes, then one final byte.
        var j = i + 2
        var params = ""
        while j < b.count, (0x30...0x3F).contains(b[j]) {
            params.append(Character(UnicodeScalar(b[j])))
            j += 1
        }
        guard j < b.count else { return (nil, j - i) }
        let final = Character(UnicodeScalar(b[j]))
        let length = j - i + 1
        let fields = params.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 1 }
        let modifier = fields.count > 1 ? fields[1] : 1
        let hasModifier = modifier > 1

        switch final {
        case "A": return (hasModifier ? .navUp : .up, length)
        case "B": return (hasModifier ? .navDown : .down, length)
        case "C": return (hasModifier ? .navRight : .right, length)
        case "D": return (hasModifier ? .navLeft : .left, length)
        case "H": return (.home, length)
        case "F": return (.end, length)
        case "Z": return (.backTab, length)
        case "~":
            switch fields.first ?? 0 {
            case 1, 7: return (.home, length)
            case 4, 8: return (.end, length)
            case 5: return (.pageUp, length)
            case 6: return (.pageDown, length)
            default: return (nil, length)
            }
        case "u":
            // kitty keyboard protocol: CSI code ; modifiers u
            let code = fields.first ?? 0
            let ctrl = modifier > 1 && ((modifier - 1) & 4) != 0
            let alt = modifier > 1 && ((modifier - 1) & 2) != 0
            switch code {
            case 27: return (.escape, length)
            case 13: return (.enter, length)
            case 9: return (modifier > 1 && ((modifier - 1) & 1) != 0 ? .backTab : .tab, length)
            case 127: return (.backspace, length)
            case 99 where ctrl: return (.ctrlC, length)
            case 33...126 where alt && !ctrl:
                return (.alt(Character(UnicodeScalar(UInt8(code))).lowercased().first ?? "?"), length)
            case 32...126 where !ctrl: return (.char(Character(UnicodeScalar(UInt8(code)))), length)
            default: return (nil, length)
            }
        default:
            return (nil, length)
        }
    }

    private static func navigational(_ key: Key) -> Key {
        switch key {
        case .up: return .navUp
        case .down: return .navDown
        case .left: return .navLeft
        case .right: return .navRight
        default: return key
        }
    }
}
