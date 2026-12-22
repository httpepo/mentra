import SwiftUI

/// The next song's artwork coming in over the shown song's while the app mixes into it, as far as the mix has come.
/// The open player sweeps it in from the top leading corner, and the compact island fades it in.
struct NextArtworkMix: View {
    enum Style {
        case sweep, fade
    }

    let playback: Playback
    /// The artwork of the first song in Up Next.
    let next: Artwork?
    let side: CGFloat
    let cornerRadius: CGFloat
    let style: Style

    var body: some View {
        if let track = playback.track, track.isMixing, let next {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playback.isPlaying)) { context in
                let progress = track.mixProgress(at: playback.position(at: context.date)) ?? 0
                let artwork = ArtworkView(artwork: next, side: side, cornerRadius: cornerRadius)
                switch style {
                case .sweep: artwork.mask { SweepMask(progress: progress) }
                case .fade: artwork.opacity(progress)
                }
            }
            .transition(.opacity)
        }
    }
}

/// Opaque behind a soft diagonal edge, which crosses the square from its top leading corner at `progress` 0 to past
/// its bottom trailing corner at 1.
private struct SweepMask: View {
    let progress: Double

    /// The width of the soft edge, as a share of the diagonal.
    private static let softness = 0.35

    var body: some View {
        let front = progress * (1 + Self.softness)
        LinearGradient(stops: [.init(color: .black, location: front - Self.softness), .init(color: .clear, location: front)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A ring in the song's color that turns around the artwork while the app mixes into the next song.
struct MixRing: View {
    let tint: Color
    let cornerRadius: CGFloat

    /// Seconds per turn.
    private static let period = 5.0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period
            RoundedRectangle(cornerRadius: cornerRadius)
                .strokeBorder(AngularGradient(colors: [tint, tint.opacity(0.12), tint], center: .center,
                                              angle: .degrees(turn * 360)),
                              lineWidth: 2)
        }
    }
}
