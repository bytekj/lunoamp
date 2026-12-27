import SwiftUI
import LunoampKit

/// The full player: song, progress, and controls.
struct NowPlayingView: View {
    @ObservedObject var model: PlayerModel
    @Environment(\.dismiss) private var dismiss
    /// Where the slider is while it's being dragged; nil otherwise.
    @State private var dragPosition: Double?

    var body: some View {
        let playback = model.playback
        VStack(spacing: 24) {
            Capsule()
                .fill(.secondary)
                .frame(width: 40, height: 5)
                .padding(.top, 8)
                .onTapGesture { dismiss() }

            Text(model.queue?.title ?? " ")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Spacer()

            Image(systemName: "music.note")
                .font(.system(size: 96))
                .foregroundStyle(Color.accentColor)
                .frame(width: 240, height: 240)
                .background(RoundedRectangle(cornerRadius: 24).fill(.quaternary))

            VStack(spacing: 6) {
                Text(playback.trackID == nil ? "Nothing playing" : playback.title)
                    .font(.title2.bold())
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text([playback.artist, playback.album].filter { !$0.isEmpty }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                let now = playback.currentPosition(now: context.date)
                let shown = dragPosition ?? now
                VStack(spacing: 4) {
                    Slider(
                        value: Binding(get: { shown }, set: { dragPosition = $0 }),
                        in: 0...max(playback.duration, 1),
                        onEditingChanged: { editing in
                            if !editing, let position = dragPosition {
                                model.seek(to: position)
                                dragPosition = nil
                            }
                        }
                    )
                    .disabled(playback.trackID == nil)
                    HStack {
                        Text(Self.time(shown))
                        Spacer()
                        Text("-" + Self.time(max(0, playback.duration - shown)))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 44) {
                Button { model.previous() } label: {
                    Image(systemName: "backward.fill").font(.title)
                }
                .accessibilityLabel("Previous")
                Button { model.playPause() } label: {
                    Image(systemName: playback.status == .playing ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 64))
                }
                .accessibilityLabel(playback.status == .playing ? "Pause" : "Play")
                Button { model.next() } label: {
                    Image(systemName: "forward.fill").font(.title)
                }
                .accessibilityLabel("Next")
            }

            Button { model.startRadio() } label: {
                Label("Radio from this song", systemImage: "dot.radiowaves.left.and.right")
            }
            .disabled(playback.trackID == nil)

            if let error = model.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            Spacer()
        }
        .padding(.horizontal, 24)
    }

    static func time(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// The bar above the tab bar showing the current song, with play/pause.
struct MiniPlayer: View {
    @ObservedObject var model: PlayerModel
    let open: () -> Void

    var body: some View {
        let playback = model.playback
        if playback.trackID != nil {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(playback.title).lineLimit(1)
                    Text(playback.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button { model.playPause() } label: {
                    Image(systemName: playback.status == .playing ? "pause.fill" : "play.fill")
                        .font(.title3)
                }
                .accessibilityLabel(playback.status == .playing ? "Pause" : "Play")
                Button { model.next() } label: {
                    Image(systemName: "forward.fill").font(.title3)
                }
                .accessibilityLabel("Next")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
        }
    }
}

extension View {
    /// Shows the mini player above the tab bar on this screen.
    func miniPlayer(model: PlayerModel, showingPlayer: Binding<Bool>) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayer(model: model) { showingPlayer.wrappedValue = true }
        }
    }
}
