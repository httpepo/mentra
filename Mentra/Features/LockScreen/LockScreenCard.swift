import AppKit
import SwiftUI

/// The Now Playing card on the lock screen, white on a dark translucent card: the artwork with a glow in the
/// song color, the title and artist, the current lyric line, the progress with times, and the transport buttons.
/// It draws from its inputs alone, so `ImageRenderer` draws it the same as its panel does.
struct LockScreenCard: View {
    enum Control {
        case previous, playPause, next
    }

    let playback: Playback
    /// The song's synced lyrics, or nil to leave the lyric line out.
    let lyrics: SyncedLyrics?
    /// Multiplies every size: `CardGeometry.scale`.
    let scale: CGFloat
    /// Blurs what lies behind the window. Off for `ImageRenderer`, which cannot draw AppKit views.
    var blursBackdrop = true
    let perform: (Control) -> Void

    var body: some View {
        if let track = playback.track {
            let shape = RoundedRectangle(cornerRadius: pt(22), style: .continuous)
            VStack(alignment: .leading, spacing: 0) {
                header(track)
                TimelineView(.animation(minimumInterval: 0.25, paused: !playback.isPlaying)) { context in
                    timed(track, at: playback.position(at: context.date))
                }
                controls
                    .padding(.top, pt(track.duration == nil ? 12 : 4))
            }
            .padding([.horizontal, .top], pt(18))
            .padding(.bottom, pt(10))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    if blursBackdrop { BackdropBlur(cornerRadius: pt(22)) }
                    shape.fill(.black.opacity(0.5))
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .animation(.smooth(duration: 0.3), value: lyrics == nil)
        }
    }

    private func header(_ track: Track) -> some View {
        HStack(spacing: pt(14)) {
            ZStack { artwork(track).id(track.artwork?.data).transition(.opacity) }
                .animation(.smooth(duration: 0.3), value: track.artwork?.data)
            VStack(alignment: .leading, spacing: pt(2)) {
                Text(track.title)
                    .font(.system(size: pt(15), weight: .semibold))
                if !track.artist.isEmpty {
                    Text(track.artist)
                        .font(.system(size: pt(13)))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .lineLimit(1)
        }
    }

    /// Shrinks a little while paused. The glow dims with it.
    private func artwork(_ track: Track) -> some View {
        let side = pt(56)
        let glow = track.artwork.map { Color(.sRGB, red: $0.tint.red, green: $0.tint.green, blue: $0.tint.blue) }
        return ZStack {
            if let artwork = track.artwork {
                Image(nsImage: artwork.image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                Color.white.opacity(0.12)
                Image(systemName: "music.note")
                    .font(.system(size: side * 0.4, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: pt(10), style: .continuous))
        .shadow(color: (glow ?? .clear).opacity(playback.isPlaying ? 0.75 : 0.35), radius: pt(20))
        .scaleEffect(playback.isPlaying ? 1 : 0.94)
        .animation(.spring(duration: 0.4), value: playback.isPlaying)
    }

    private func timed(_ track: Track, at position: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let lyrics {
                lyricLine(lyrics.line(at: position))
                    .padding(.top, pt(14))
            }
            if let duration = track.duration {
                progress(position, of: duration)
                    .padding(.top, pt(lyrics == nil ? 16 : 12))
            }
        }
    }

    /// A music note stands in during instrumental breaks and before the first line.
    private func lyricLine(_ line: SyncedLyrics.Line?) -> some View {
        ZStack(alignment: .leading) {
            Group {
                if let text = line?.text, !text.isEmpty {
                    Text(text)
                } else {
                    Image(systemName: "music.note")
                        .foregroundStyle(.white.opacity(0.4))
                }
            }
            .id(line?.time)
            .transition(.opacity)
        }
        .font(.system(size: pt(14), weight: .medium))
        .lineLimit(1)
        .frame(maxWidth: .infinity, minHeight: pt(18), alignment: .leading)
        .animation(.smooth(duration: 0.3), value: line?.time)
    }

    private func progress(_ position: TimeInterval, of duration: TimeInterval) -> some View {
        VStack(spacing: pt(5)) {
            Capsule()
                .fill(.white.opacity(0.2))
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(.white.opacity(0.9))
                            .frame(width: max(proxy.size.height, proxy.size.width * min(position / duration, 1)))
                    }
                }
                .frame(height: pt(4))
            HStack {
                Text(Self.clock(position))
                Spacer()
                // Rounded up, so the two times add up to the song's length.
                Text("-" + Self.clock((duration - position).rounded(.up)))
            }
            .font(.system(size: pt(10.5), weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
        }
    }

    private var controls: some View {
        HStack(spacing: pt(28)) {
            button(.previous, symbol: "backward.fill", size: 19, label: "Previous Track")
            button(.playPause, symbol: playback.isPlaying ? "pause.fill" : "play.fill", size: 27,
                   label: playback.isPlaying ? "Pause" : "Play")
            button(.next, symbol: "forward.fill", size: 19, label: "Next Track")
        }
        .frame(maxWidth: .infinity)
    }

    private func button(_ control: Control, symbol: String, size: CGFloat, label: String) -> some View {
        Button { perform(control) } label: {
            Image(systemName: symbol)
                .font(.system(size: pt(size)))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: pt(48), height: pt(40))
                .contentShape(.rect)
        }
        .buttonStyle(PressFeedback())
        .accessibilityLabel(label)
    }

    private func pt(_ points: CGFloat) -> CGFloat { points * scale }

    private static func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(max(seconds, 0))
        return Duration.seconds(whole).formatted(.time(pattern: whole >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

private struct PressFeedback: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// What lies behind the window, blurred by the window server. NSVisualEffectView limits its material to
/// `maskImage`, so the mask carries the card's continuous corners.
private struct BackdropBlur: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.maskImage = Self.mask(cornerRadius: cornerRadius)
    }

    /// A stretchable rounded rectangle: the corners stay fixed and the one-point middle stretches.
    private static func mask(cornerRadius radius: CGFloat) -> NSImage {
        // A continuous corner reaches about 1.53 radii along each edge.
        let corner = (radius * 1.6).rounded(.up)
        let side = corner * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath)
            context.setFillColor(.black)
            context.fillPath()
            return true
        }
        image.capInsets = NSEdgeInsets(top: corner, left: corner, bottom: corner, right: corner)
        image.resizingMode = .stretch
        return image
    }
}
