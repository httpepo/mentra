import SwiftUI

/// The next song in the `medium` card before the shown song hands over to it: its artwork, title and artist, and a
/// ring that drains to the handover with the seconds left inside it.
struct UpNextPreviewView: View {
    let preview: UpNextPreview
    let metrics: NotchMetrics
    @AppStorage(Prefs.matchSongColor) private var matchSongColor: Bool

    var body: some View {
        HStack(spacing: 14) {
            ArtworkView(artwork: preview.song.artwork, side: 52, cornerRadius: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text("Up Next")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                Text(preview.song.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                if !preview.song.artist.isEmpty {
                    Text(preview.song.artist)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            CountdownRing(handover: preview.handover, tint: matchSongColor ? preview.tint.color : .white)
        }
        .padding(.horizontal, 22)
        .padding(.top, metrics.notch.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A ring that is full `UpNextPreview.lead` seconds before `handover` and empty at it, with the whole seconds left.
private struct CountdownRing: View {
    let handover: Date
    let tint: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let left = max(handover.timeIntervalSince(context.date), 0)
            let seconds = Int(left.rounded(.up))
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.14), lineWidth: 3.5)
                Circle()
                    .trim(from: 0, to: min(left / UpNextPreview.lead, 1))
                    .stroke(tint, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(seconds)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.smooth(duration: 0.3), value: seconds)
            }
            .frame(width: 34, height: 34)
        }
    }
}
