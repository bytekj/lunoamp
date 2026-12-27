import SwiftUI

/// Opens the list of themes. The root view sets it; the plain screens use it
/// for their Themes button.
struct ShowThemesAction {
    let open: () -> Void
    func callAsFunction() { open() }
}

private struct ShowThemesKey: EnvironmentKey {
    static let defaultValue: ShowThemesAction? = nil
}

extension EnvironmentValues {
    var showThemes: ShowThemesAction? {
        get { self[ShowThemesKey.self] }
        set { self[ShowThemesKey.self] = newValue }
    }
}

/// A Themes button for the plain screens' navigation bar.
private struct ThemesButton: ViewModifier {
    @Environment(\.showThemes) private var showThemes

    func body(content: Content) -> some View {
        // The check sits inside the item, where any iOS version allows an
        // `if`; the root view always sets showThemes, so it's never empty.
        content.toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if let showThemes {
                    Button { showThemes() } label: {
                        Label("Themes", systemImage: "paintpalette")
                    }
                }
            }
        }
    }
}

extension View {
    func themesButton() -> some View {
        modifier(ThemesButton())
    }
}

/// The list of themes, with the plain screens as the first choice.
struct ThemePickerView: View {
    let catalog: ThemeCatalog
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(id: ThemeCatalog.nativeID,
                        name: "Plain",
                        detail: "The standard iPhone screens.")
                    ForEach(catalog.themes) { theme in
                        row(id: theme.id, name: theme.name, detail: theme.description)
                    }
                } footer: {
                    Text("Themes are HTML pages built into the app. They show your Music library and control playback the same way.")
                }
            }
            .navigationTitle("Themes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(id: String, name: String, detail: String?) -> some View {
        Button {
            selection = id
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(.primary)
                    if let detail {
                        Text(detail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if selection == id {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                }
            }
        }
    }
}
