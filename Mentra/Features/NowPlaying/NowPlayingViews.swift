import SwiftUI

// MARK: - Compact island

/// The artwork in the left wing and thin bars in the right one that move while music plays. While the app mixes into
/// the next song, the next song's artwork fades in over the artwork and the bars ripple.
struct NowPlayingCompactView: View {
    let service: NowPlayingService
    let metrics: NotchMetrics
    @AppStorage(Prefs.matchSongColor) private var matchSongColor: Bool

    var body: some View {
        let track = service.playback.track
        let side = max(metrics.notch.height - 10, 14)
        CompactWings(metrics: metrics) {
            ArtworkView(artwork: track?.artwork, side: side, cornerRadius: side * 0.26)
                .overlay {
                    NextArtworkMix(playback: service.playback, next: service.upNext?.items.first?.artwork,
                                   side: side, cornerRadius: side * 0.26, style: .fade)
                }
                .id(track?.artwork?.data)
                .transition(.opacity)
        } trailing: {
            LevelBars(isPlaying: service.playback.isPlaying, isMixing: track?.isMixing == true,
                      tint: track?.tint(matching: matchSongColor) ?? .white, height: side * 0.62)
        }
        .animation(.smooth(duration: 0.3), value: track?.artwork?.data)
        .animation(.smooth(duration: 0.4), value: track?.isMixing)
    }
}

/// Thin bars that bounce while playing and lie flat while paused.
private struct LevelBars: View {
    let isPlaying: Bool
    /// Ripples the bars out from the middle in a wave instead of bouncing them.
    let isMixing: Bool
    let tint: Color
    let height: CGFloat

    private static let barWidth: CGFloat = 2.5
    private static let speeds: [Double] = [5.2, 7.7, 6.3, 8.6, 5.8, 7.1]
    /// Waves a second that start from the middle bars while mixing.
    private static let rippleRate = 1.1
    /// How far a wave lags behind for each bar it travels out, in waves.
    private static let rippleLag = 0.2

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Self.speeds.indices, id: \.self) { index in
                Capsule()
                    .fill(tint)
                    .frame(width: Self.barWidth, height: max(height * level(index, at: 0), Self.barWidth))
                    .loopedByWindowServer(isPlaying ? [loop(index)] : [])
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private func loop(_ index: Int) -> LayerLoop {
        let bothSinesRepeatAfter = 62 * .pi / Self.speeds[index]
        let period = isMixing ? 1 / Self.rippleRate : bothSinesRepeatAfter
        let steps = Int((period / 0.14).rounded())
        let heights = (0...steps).map { height * level(index, at: period * Double($0) / Double(steps)) }
        return LayerLoop(keyPath: "bounds.size.height", values: heights, period: period)
    }

    private func level(_ index: Int, at time: Double) -> CGFloat {
        guard isPlaying else { return 0.16 }
        if isMixing {
            let distance = abs(Double(index) - Double(Self.speeds.count - 1) / 2)
            return 0.25 + 0.75 * (0.5 + 0.5 * sin(2 * .pi * (time * Self.rippleRate - distance * Self.rippleLag)))
        }
        let speed = Self.speeds[index]
        let wave = abs(sin(time * speed / 2 + Double(index))) * 0.6 + abs(sin(time * speed / 3.1 + 2)) * 0.4
        return 0.22 + 0.78 * wave
    }
}

// MARK: - Expanded island

struct NowPlayingPage: View {
    let service: NowPlayingService
    /// True while the page shows the playing app's queue where the song's name and progress are.
    @Binding var isShowingQueue: Bool

    var body: some View {
        ZStack {
            if let track = service.playback.track {
                TrackPanel(service: service, track: track, isShowingQueue: $isShowingQueue)
                    .transition(.opacity)
            } else {
                IdlePanel(service: service)
                    .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .animation(.smooth(duration: 0.3), value: service.playback.track == nil)
    }
}

private struct IdlePanel: View {
    let service: NowPlayingService
    @AppStorage(Prefs.defaultPlayer) private var defaultPlayer: ScriptablePlayer

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "music.note")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(.white.opacity(0.3))
            Text("Nothing Playing")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.65))
            Text("Play something in Music, Spotify or a browser.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.4))
            if defaultPlayer.isInstalled {
                Button { service.openPlayerApp() } label: {
                    Text("Open \(defaultPlayer.title)")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(.white.opacity(0.14), in: .capsule)
                }
                .buttonStyle(PressableStyle())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TrackPanel: View {
    let service: NowPlayingService
    let track: Track
    @Binding var isShowingQueue: Bool
    @AppStorage(Prefs.matchSongColor) private var matchSongColor: Bool
    @AppStorage(Prefs.showLyrics) private var showLyrics: Bool

    var body: some View {
        let tint = track.tint(matching: matchSongColor)
        let lyrics: SyncedLyrics? = if showLyrics, case .found(let lyrics)? = service.lyrics[track.key] { lyrics } else { nil }
        HStack(spacing: 18) {
            Button { service.openPlayerApp() } label: {
                ArtworkView(artwork: track.artwork, side: 112, cornerRadius: 16)
                    .overlay {
                        if case .ready(let url) = service.animatedArtwork.motionArt(for: track) {
                            MotionArtworkView(url: url, side: 112, cornerRadius: 16, isPlaying: service.playback.isPlaying)
                                .id(url)
                        }
                    }
                    .overlay {
                        NextArtworkMix(playback: service.playback, next: service.upNext?.items.first?.artwork,
                                       side: 112, cornerRadius: 16, style: .sweep)
                    }
                    .overlay {
                        if track.isMixing {
                            MixRing(tint: tint, cornerRadius: 21)
                                .padding(-5)
                                .transition(.opacity)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) { AppBadge(bundleID: track.bundleID).offset(x: 6, y: 6) }
            }
            .buttonStyle(PressableStyle(pressedScale: 0.96))
            .help("Open \(AppIcons.name(for: service.playerApp) ?? "the App")")
            .id(track.artwork?.data)
            .transition(.opacity)

            VStack(alignment: .leading, spacing: 0) {
                if isShowingQueue {
                    QueuePanel(upNext: service.upNext, track: track, tint: tint) { service.perform($0) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .transition(.blurReplace)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(track.title)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text(track.artist)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if track.isMixing {
                                TrackBadge(symbol: "arrow.triangle.merge", title: "AutoMix", tint: tint)
                                    .transition(.opacity)
                            }
                            if let quality = track.quality {
                                TrackBadge(title: quality.title)
                                    .help(quality.detail ?? "")
                            }
                        }
                        .padding(.top, 1)
                        Spacer(minLength: 4)
                        SongClock(isPlaying: service.playback.isPlaying) { now in
                            let position = service.playback.position(at: now)
                            VStack(alignment: .leading, spacing: 7) {
                                if let lyrics {
                                    LyricLine(line: lyrics.line(at: position), tint: tint)
                                }
                                if let duration = track.duration {
                                    ScrubBar(position: position, duration: duration,
                                             mix: track.transition.flatMap { $0.isAudibleMix ? $0 : nil },
                                             tint: tint) { service.seek(to: $0) }
                                }
                            }
                        }
                        Spacer(minLength: 4)
                    }
                    .transition(.blurReplace)
                }
                ControlsRow(service: service, tint: tint, isShowingQueue: $isShowingQueue)
            }
        }
        .animation(.smooth(duration: 0.3), value: track.artwork?.data)
        .animation(.smooth(duration: 0.4), value: track.isMixing)
        .animation(.smooth(duration: 0.3), value: lyrics == nil)
        .animation(.smooth(duration: 0.28), value: isShowingQueue)
        .task(id: track.key) { await service.refreshModes() }
    }
}

private struct SongClock<Content: View>: View {
    let isPlaying: Bool
    @ViewBuilder let content: (Date) -> Content
    @State private var ticks = 0

    var body: some View {
        let _ = ticks
        content(.now)
            .task(id: isPlaying) {
                var next = SuspendingClock.now
                while isPlaying {
                    next += .milliseconds(100)
                    guard (try? await Task.sleep(until: next, clock: .suspending)) != nil else { return }
                    ticks += 1
                }
            }
    }
}

/// A small capsule at the end of the artist line, such as the song's audio quality.
private struct TrackBadge: View {
    var symbol: String?
    let title: String
    var tint: Color = .white

    var body: some View {
        HStack(spacing: 3) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 8, weight: .bold))
            }
            Text(title)
                .font(.system(size: 9, weight: .semibold))
        }
        .foregroundStyle(tint.opacity(0.85))
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(tint.opacity(0.16), in: .capsule)
        .fixedSize()
    }
}

private struct LyricLine: View {
    let line: SyncedLyrics.Line?
    let tint: Color

    var body: some View {
        Text(line?.text ?? "")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 15, alignment: .leading)
            .id(line?.time)
            .transition(.opacity.combined(with: .offset(y: 4)))
            .animation(.smooth(duration: 0.25), value: line?.time)
    }
}

/// The song's progress, with elapsed and remaining time. Dragging or clicking it seeks.
private struct ScrubBar: View {
    let position: TimeInterval
    let duration: TimeInterval
    /// An audible transition into the next song, marked as a lighter stretch of the bar so the mix's start shows.
    let mix: SongTransition?
    let tint: Color
    let seek: (TimeInterval) -> Void
    @State private var dragPosition: TimeInterval?

    var body: some View {
        let shown = dragPosition ?? position
        HStack(spacing: 8) {
            Text(shown.clock)
                .frame(width: 34, alignment: .trailing)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2))
                    if let mix {
                        let start = min(max(mix.start / duration, 0), 1)
                        let width = max(proxy.size.width * (min(max(mix.end / duration, start), 1) - start), 4)
                        Capsule().fill(.white.opacity(0.45))
                            .frame(width: width)
                            .offset(x: min(proxy.size.width * start, proxy.size.width - width))
                    }
                    Capsule().fill(tint)
                        .frame(width: max(proxy.size.height, proxy.size.width * min(shown / duration, 1)))
                }
                .frame(height: dragPosition == nil ? 4 : 7)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        dragPosition = duration * min(max(value.location.x / proxy.size.width, 0), 1)
                    }
                    .onEnded { _ in
                        if let dragPosition { seek(dragPosition) }
                        dragPosition = nil
                    })
            }
            .frame(height: 14)
            Text("-" + (duration - shown).clock)
                .frame(width: 38, alignment: .leading)
        }
        .font(.system(size: 10, weight: .medium).monospacedDigit())
        .foregroundStyle(.white.opacity(0.5))
        .animation(.snappy(duration: 0.15), value: dragPosition == nil)
    }
}

private struct ControlsRow: View {
    let service: NowPlayingService
    let tint: Color
    @Binding var isShowingQueue: Bool
    @AppStorage(Prefs.musicLeftButtons) private var leftButtons: LeftButtons

    var body: some View {
        HStack(spacing: 0) {
            modeButtons
                .contextMenu { modesMenu }
                .frame(width: Self.sideWidth, alignment: .leading)
            Spacer(minLength: 0)
            HStack(spacing: 24) {
                IslandButton(symbol: "backward.fill", size: 15) { service.previousTrack() }
                IslandButton(symbol: service.playback.isPlaying ? "pause.fill" : "play.fill", size: 22) {
                    service.togglePlayPause()
                }
                IslandButton(symbol: "forward.fill", size: 15) { service.nextTrack() }
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                if offersQueue {
                    QueueButton(isOn: $isShowingQueue)
                        .transition(.opacity)
                }
                OutputMenu(outputs: service.outputs)
                    .frame(width: 30, alignment: .trailing)
            }
            .frame(width: Self.sideWidth, alignment: .trailing)
        }
        .frame(height: 30)
        .animation(.smooth(duration: 0.2), value: offersQueue)
    }

    /// Room for two buttons on each side, so the transport buttons stay centered.
    private static let sideWidth: CGFloat = 60

    /// True for an app whose queue Mentra shows. The button also stays while the queue is open, as the way back.
    private var offersQueue: Bool {
        isShowingQueue || service.upNext != nil
    }

    private var modeButtons: some View {
        HStack(spacing: 4) {
            switch leftButtons {
            case .shuffleAndRepeat:
                shuffleButton
                repeatButton
            case .favoriteAndRepeat:
                favoriteButton
                repeatButton
            case .repeatOnly:
                repeatButton
            case .hidden:
                Color.clear
            }
        }
    }

    private var shuffleButton: some View {
        let shuffle = service.modes.shuffle
        return ModeButton(symbol: "shuffle", title: shuffle.map { $0 ? "Shuffle On" : "Shuffle Off" } ?? "Shuffle",
                          isOn: shuffle, tint: tint, action: service.toggleShuffle)
    }

    private var repeatButton: some View {
        let mode = service.modes.repeatMode
        return ModeButton(symbol: mode == .one ? "repeat.1" : "repeat", title: mode.map(repeatTitle) ?? "Repeat",
                          isOn: mode.map { $0 != .off }, tint: tint, action: service.cycleRepeat)
    }

    private var favoriteButton: some View {
        let favorited = service.modes.favorited
        return ModeButton(symbol: favorited == true ? "heart.fill" : "heart", title: "Favorite",
                          isOn: favorited, tint: tint, action: service.toggleFavorite)
    }

    private func repeatTitle(_ mode: RepeatMode) -> String {
        "Repeat \(mode.title(in: service.scriptablePlayer))"
    }

    /// Every mode the playing app has, then the choice of button. With an app Mentra cannot ask, only the choice.
    @ViewBuilder private var modesMenu: some View {
        let modes = service.modes
        if let shuffle = modes.shuffle {
            Toggle("Shuffle", isOn: Binding(get: { shuffle }, set: { service.perform(.shuffle($0)) }))
        }
        if let current = modes.repeatMode {
            ForEach(service.repeatModes, id: \.self) { mode in
                Toggle(repeatTitle(mode),
                       isOn: Binding(get: { current == mode }, set: { if $0 { service.perform(.repeatMode(mode)) } }))
            }
        }
        if let favorited = modes.favorited {
            Toggle("Favorite", isOn: Binding(get: { favorited }, set: { service.perform(.favorite($0)) }))
        }
        if modes != PlayerModes() {
            Divider()
        }
        Picker("Left Buttons", selection: $leftButtons) {
            ForEach(LeftButtons.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
    }
}

/// Dimmed when the playing app cannot be asked.
private struct ModeButton: View {
    let symbol: String
    let title: String
    let isOn: Bool?
    let tint: Color
    let action: () -> Void

    var body: some View {
        let isLit = isOn == true
        IslandButton(symbol: symbol, size: 13, tint: isLit ? tint : .white, action: action)
            .opacity(isLit ? 1 : 0.55)
            .background(tint.opacity(isLit ? 0.2 : 0), in: .rect(cornerRadius: 8))
            .animation(.smooth(duration: 0.2), value: isLit)
            .disabled(isOn == nil)
            .help(title)
    }
}

/// Switches the page between the song and its app's queue.
private struct QueueButton: View {
    @Binding var isOn: Bool

    var body: some View {
        IslandButton(symbol: "list.bullet", size: 13) { isOn.toggle() }
            .opacity(isOn ? 1 : 0.55)
            .background(.white.opacity(isOn ? 0.16 : 0), in: .rect(cornerRadius: 8))
            .frame(width: 30)
            .help("Queue")
    }
}

private struct IslandButton: View {
    let symbol: String
    let size: CGFloat
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 14, height: size + 14)
                .contentShape(Rectangle())
                .animation(.smooth(duration: 0.2), value: symbol)
        }
        .buttonStyle(PressableStyle(tint: tint))
    }
}

private struct PressableStyle: ButtonStyle {
    /// How far the label shrinks while pressed.
    var pressedScale: CGFloat = 0.86
    var tint: Color = .white
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(tint.opacity(isEnabled ? 1 : 0.35))
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// Picks the system output device.
private struct OutputMenu: View {
    let outputs: AudioOutputs

    var body: some View {
        Menu {
            Picker("Output", selection: Binding(get: { outputs.currentID }, set: { if let id = $0 { outputs.select(id) } })) {
                ForEach(outputs.devices) { device in
                    Text(device.name).tag(Optional(device.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Image(systemName: outputs.current?.symbolName ?? "speaker.wave.2")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Output")
    }
}

// MARK: - Shared pieces

struct ArtworkView: View {
    let artwork: Artwork?
    let side: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        ZStack {
            if let artwork {
                Image(nsImage: artwork.image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                Color.white.opacity(0.12)
                Image(systemName: "music.note")
                    .font(.system(size: side * 0.42, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: cornerRadius))
    }
}

/// The playing app's icon, badged on the artwork.
private struct AppBadge: View {
    let bundleID: String?

    var body: some View {
        if let icon = AppIcons.icon(for: bundleID) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 26, height: 26)
                .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
        }
    }
}

@MainActor
private enum AppIcons {
    private static var cache: [String: NSImage] = [:]
    private static var names: [String: String] = [:]

    static func icon(for bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let icon = cache[bundleID] { return icon }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleID] = icon
        return icon
    }

    /// The app's name as Finder shows it, such as "Music".
    static func name(for bundleID: String) -> String? {
        if let name = names[bundleID] { return name }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        names[bundleID] = name
        return name
    }
}

extension TimeInterval {
    /// The time as a player shows it: "3:07", or "1:02:03" from an hour up.
    var clock: String {
        let total = Int(max(self, 0))
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }
}

extension SongColor {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
}

private extension Track {
    /// The song color, or white when the user turned matching off or the artwork has no color.
    func tint(matching matchSongColor: Bool) -> Color {
        guard matchSongColor, let tint = artwork?.tint else { return .white }
        return tint.color
    }
}
