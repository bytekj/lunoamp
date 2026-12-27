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

/// The app's one screen. HTML themes will be shown here; until a theme is
/// chosen (or if one fails to load) the plain native screens are shown.
struct RootView: View {
    @ObservedObject var model: PlayerModel

    var body: some View {
        // Switch point for HTML themes: show the theme's web view here,
        // driven by model.messages and model.perform(_:), with
        // NativePlayerView as the fallback.
        NativePlayerView(model: model)
    }
}
