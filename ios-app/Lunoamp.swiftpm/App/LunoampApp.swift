import SwiftUI

@main
struct LunoampApp: App {
    @StateObject private var model = PlayerModel()

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .task { await model.start() }
        }
    }
}

/// The app's one screen: the chosen HTML theme once the library is ready,
/// otherwise (or if the theme can't load) the plain native screens.
struct RootView: View {
    @ObservedObject var model: PlayerModel
    @AppStorage("lunoamp.theme") private var themeID = ThemeCatalog.defaultThemeID
    @State private var showingThemes = false
    /// A theme that failed to load this time, so the plain screens show instead.
    @State private var failedThemeID: String?
    @State private var failureMessage: String?

    private let catalog = ThemeCatalog.bundled

    var body: some View {
        content
            .environment(\.showThemes, ShowThemesAction { showingThemes = true })
            .sheet(isPresented: $showingThemes) {
                ThemePickerView(catalog: catalog, selection: $themeID)
            }
            .onChange(of: themeID) { _ in failedThemeID = nil }
            .alert("The theme didn't load",
                   isPresented: Binding(get: { failureMessage != nil },
                                        set: { if !$0 { failureMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Showing the plain screens instead. \(failureMessage ?? "")")
            }
    }

    @ViewBuilder
    private var content: some View {
        if model.loadState == .ready,
           let root = catalog.root,
           let theme = catalog.theme(id: themeID),
           failedThemeID != theme.id {
            ThemeWebView(theme: theme, root: root, model: model,
                         onShowThemes: { showingThemes = true },
                         onFailure: { message in
                             failedThemeID = theme.id
                             failureMessage = message
                         })
                .background(Color(theme.backgroundColor))
                .ignoresSafeArea()
                .preferredColorScheme(theme.colorScheme)
        } else {
            NativePlayerView(model: model)
        }
    }
}
