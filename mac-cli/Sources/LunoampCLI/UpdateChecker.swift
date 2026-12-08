import Foundation

/// The version of this build. Keep it equal to the `mac-cli/VERSION` file:
/// a running player compares it with that file on GitHub's main branch.
enum LunoampVersion {
    static let current = "0.3.0"
    static let repository = "bytekj/lunoamp"
    static let versionURL = URL(string: "https://raw.githubusercontent.com/bytekj/lunoamp/main/mac-cli/VERSION")!
    static let zipURL = "https://github.com/bytekj/lunoamp/archive/refs/heads/main.zip"
    static let changesURL = "https://github.com/bytekj/lunoamp/commits/main"

    /// True when `a` is a newer dotted version than `b` (e.g. 0.10.0 > 0.9.2).
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0
            let r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}

/// Checks GitHub for a newer version in the background.
/// Set LUNOAMP_NO_UPDATE_CHECK=1 to turn it off.
final class UpdateChecker {
    enum Status: Equatable {
        case disabled
        case checking
        case upToDate
        case available(String)
        /// GitHub answered, but main has no VERSION file yet.
        case notPublished
        /// No answer: offline, or GitHub unreachable.
        case failed
    }

    private let lock = NSLock()
    private var _status: Status = .checking
    private var lastCheck = Date.distantPast
    private let interval: TimeInterval = 6 * 60 * 60

    var status: Status {
        lock.lock(); defer { lock.unlock() }
        return _status
    }

    static var isDisabled: Bool {
        ProcessInfo.processInfo.environment["LUNOAMP_NO_UPDATE_CHECK"] == "1"
    }

    /// Starts a check if the last one was long enough ago. Returns at once.
    func checkIfDue() {
        if Self.isDisabled { setStatus(.disabled); return }
        guard Date().timeIntervalSince(lastCheck) >= interval else { return }
        lastCheck = Date()
        var request = URLRequest(url: LunoampVersion.versionURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.setValue("lunoamp/\(LunoampVersion.current)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let self else { return }
            if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                self.setStatus(.notPublished)
                return
            }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let data, let text = String(data: data, encoding: .utf8) else {
                self.setStatus(.failed)
                return
            }
            let latest = text.trimmingCharacters(in: .whitespacesAndNewlines)
            self.setStatus(LunoampVersion.isNewer(latest, than: LunoampVersion.current) ? .available(latest) : .upToDate)
        }.resume()
    }

    /// Waits for one check to finish, for the `lunoamp update` command.
    func checkNow(timeout: TimeInterval = 10) -> Status {
        lastCheck = .distantPast
        checkIfDue()
        let deadline = Date().addingTimeInterval(timeout)
        while status == .checking, Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        return status
    }

    private func setStatus(_ status: Status) {
        lock.lock(); _status = status; lock.unlock()
    }
}

/// How this copy of lunoamp was installed, so update steps fit it.
enum Installation {
    /// The git checkout this binary was built in, if any.
    static var gitRoot: URL? {
        for start in [executableURL, URL(fileURLWithPath: FileManager.default.currentDirectoryPath)] {
            var dir = start.deletingLastPathComponent()
            if start.hasDirectoryPath { dir = start }
            for _ in 0..<8 {
                if FileManager.default.fileExists(atPath: dir.appendingPathComponent(".git").path),
                   FileManager.default.fileExists(atPath: dir.appendingPathComponent("mac-cli/Package.swift").path) {
                    return dir
                }
                let parent = dir.deletingLastPathComponent()
                if parent.path == dir.path { break }
                dir = parent
            }
        }
        return nil
    }

    /// The source folder (mac-cli) this binary was built in, if it can be found.
    static var sourceFolder: URL? {
        var dir = executableURL.deletingLastPathComponent()
        for _ in 0..<5 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("Package.swift").path) { return dir }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    static var isInstalledOnPath: Bool {
        executableURL.path.hasPrefix("/usr/local/bin") || executableURL.path.hasPrefix("/opt/homebrew/bin")
    }

    private static var executableURL: URL {
        let path = Bundle.main.executablePath ?? CommandLine.arguments[0]
        return URL(fileURLWithPath: path).resolvingSymlinksInPath()
    }

    /// Step-by-step update instructions for this copy.
    static func updateSteps(latest: String?) -> [String] {
        var lines: [String] = []
        if let latest {
            lines.append("lunoamp \(latest) is available. You have \(LunoampVersion.current).")
        } else {
            lines.append("You have lunoamp \(LunoampVersion.current).")
        }
        lines.append("What changed: \(LunoampVersion.changesURL)")
        lines.append("")
        if let root = gitRoot {
            lines.append("You cloned it with git, so in Terminal run:")
            lines.append("")
            lines.append("  cd \"\(root.appendingPathComponent("mac-cli").path)\"")
            lines.append("  git pull")
            lines.append("  swift build -c release")
        } else {
            lines.append("You downloaded it as a ZIP (or installed only the binary):")
            lines.append("")
            lines.append("  1. Download the new ZIP: \(LunoampVersion.zipURL)")
            lines.append("  2. Unzip it, then in Terminal:")
            lines.append("       cd ~/Downloads/lunoamp-main/mac-cli")
            lines.append("       swift build -c release")
            if let source = sourceFolder {
                lines.append("     (Your current copy was built in \(source.path).)")
            }
        }
        if isInstalledOnPath || gitRoot == nil {
            lines.append("  Then, if you installed it to run from anywhere:")
            lines.append("       sudo cp .build/release/lunoamp /usr/local/bin/")
        }
        lines.append("")
        lines.append("Quit the player (q) and start lunoamp again to use the new version.")
        return lines
    }
}
