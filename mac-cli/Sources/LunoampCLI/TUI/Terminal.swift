#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Puts the terminal into full screen raw mode and restores it afterwards.
final class Terminal {
    private var original = termios()
    private var active = false

    static var isInteractive: Bool {
        isatty(STDIN_FILENO) == 1 && isatty(STDOUT_FILENO) == 1
    }

    func start() {
        guard !active else { return }
        tcgetattr(STDIN_FILENO, &original)
        var raw = original
        raw.c_lflag &= ~tcflag_t(ECHO | ICANON | ISIG | IEXTEN)
        raw.c_iflag &= ~tcflag_t(IXON | ICRNL | BRKINT | INPCK | ISTRIP)
        raw.c_oflag &= ~tcflag_t(OPOST)
        raw.c_cflag |= tcflag_t(CS8)
        withUnsafeMutableBytes(of: &raw.c_cc) { cc in
            cc[Int(VMIN)] = 0
            cc[Int(VTIME)] = 0
        }
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw)
        active = true
        // Alternate screen, hide cursor, and ask terminals that support the
        // kitty keyboard protocol (kitty, Ghostty, WezTerm, iTerm2) to report
        // modifier keys, which lets Cmd+arrows through where the terminal allows it.
        output("\u{1B}[?1049h\u{1B}[?25l\u{1B}[2J\u{1B}[>1u")
    }

    func stop() {
        guard active else { return }
        output("\u{1B}[<u\u{1B}[0m\u{1B}[2J\u{1B}[?25h\u{1B}[?1049l")
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &original)
        active = false
    }

    /// Rows and columns of the terminal window.
    func size() -> (rows: Int, cols: Int) {
        var ws = winsize()
        if ioctl(STDOUT_FILENO, UInt(TIOCGWINSZ), &ws) == 0, ws.ws_row > 0, ws.ws_col > 0 {
            return (Int(ws.ws_row), Int(ws.ws_col))
        }
        return (24, 80)
    }

    func output(_ text: String) {
        var bytes = Array(text.utf8)
        var written = 0
        while written < bytes.count {
            let n = bytes.withUnsafeMutableBytes { buf in
                write(STDOUT_FILENO, buf.baseAddress! + written, buf.count - written)
            }
            if n <= 0 { break }
            written += n
        }
    }

    /// Waits up to `timeoutMs` for input and returns whatever bytes arrived.
    func readBytes(timeoutMs: Int) -> [UInt8] {
        var fds = [pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)]
        guard poll(&fds, 1, Int32(timeoutMs)) > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: 1024)
        let n = read(STDIN_FILENO, &buffer, buffer.count)
        return n > 0 ? Array(buffer[0..<n]) : []
    }
}
