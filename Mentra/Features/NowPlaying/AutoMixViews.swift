import SwiftUI

struct NextArtworkMix: View {
    enum Style {
        case sweep, fade
    }

    let playback: Playback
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

private struct SweepMask: View {
    let progress: Double

    private static let softness = 0.35

    var body: some View {
        let front = progress * (1 + Self.softness)
        LinearGradient(stops: [.init(color: .black, location: front - Self.softness), .init(color: .clear, location: front)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct MixRing: View {
    let tint: Color
    let cornerRadius: CGFloat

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
