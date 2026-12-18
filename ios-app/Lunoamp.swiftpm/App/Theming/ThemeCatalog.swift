import Foundation
import SwiftUI
import UIKit
import LunoampKit

/// One HTML theme: a folder in `Themes/` with a `theme.json` and the page it
/// names. See Themes/README.md for the format.
struct Theme: Identifiable, Equatable, Decodable {
    let id: String
    let name: String
    let version: String
    let author: String?
    let description: String?
    /// The ThemeBridge version the theme was written for.
    let bridgeVersion: Int
    /// The page to load, relative to the theme's folder.
    let entry: String
    /// Shown behind the page while it loads and under the notch, as `#rrggbb`.
    let background: String?
    /// `light` for light status bar text over a dark theme, `dark` otherwise.
    let statusBar: String?

    /// Set after decoding: where the theme lives.
    var folder: URL = URL(fileURLWithPath: "/")

    private enum CodingKeys: String, CodingKey {
        case id, name, version, author, description, bridgeVersion, entry, background, statusBar
    }

    var entryURL: URL { folder.appendingPathComponent(entry) }

    var backgroundColor: UIColor { UIColor(hex: background) ?? .black }

    /// The colour scheme that gives the status bar the theme's text colour.
    var colorScheme: ColorScheme { statusBar == "dark" ? .light : .dark }
}

/// The themes built into the app.
struct ThemeCatalog {
    /// Stored as the choice when the plain native screens are wanted.
    static let nativeID = "native"
    /// What the app starts with: the plain screens, until the user picks a
    /// theme from the Themes button.
    static let defaultThemeID = nativeID

    /// The `Themes` folder: the root a theme page may read files from.
    let root: URL?
    let themes: [Theme]

    static let bundled = ThemeCatalog(root: bundledThemesFolder())

    /// Finds the `Themes` folder in the built app. An Xcode app package
    /// copies target resources into the app itself (it has no
    /// `Bundle.module`), but look in any resource bundle inside it too.
    private static func bundledThemesFolder() -> URL? {
        if let url = Bundle.main.url(forResource: "Themes", withExtension: nil) {
            return url
        }
        let inner = (try? FileManager.default.contentsOfDirectory(
            at: Bundle.main.bundleURL, includingPropertiesForKeys: nil)) ?? []
        for bundleURL in inner where bundleURL.pathExtension == "bundle" {
            let url = bundleURL.appendingPathComponent("Themes")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    init(root: URL?) {
        self.root = root
        guard let root else {
            themes = []
            return
        }
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        themes = folders
            .filter { !$0.lastPathComponent.hasPrefix("_") }
            .compactMap { folder -> Theme? in
                guard let data = try? Data(contentsOf: folder.appendingPathComponent("theme.json")),
                      var theme = try? JSONDecoder().decode(Theme.self, from: data),
                      theme.bridgeVersion <= ThemeBridge.version
                else { return nil }
                theme.folder = folder
                guard FileManager.default.fileExists(atPath: theme.entryURL.path) else { return nil }
                return theme
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func theme(id: String) -> Theme? {
        themes.first { $0.id == id }
    }
}

extension UIColor {
    /// Reads `#rgb` or `#rrggbb`.
    convenience init?(hex: String?) {
        guard var text = hex?.trimmingCharacters(in: .whitespaces), text.hasPrefix("#") else { return nil }
        text.removeFirst()
        if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(red: CGFloat((value >> 16) & 0xff) / 255,
                  green: CGFloat((value >> 8) & 0xff) / 255,
                  blue: CGFloat(value & 0xff) / 255,
                  alpha: 1)
    }
}
