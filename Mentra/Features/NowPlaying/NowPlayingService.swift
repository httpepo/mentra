import Foundation
import Observation

/// Follows the system Now Playing state through MentraBridge and controls the app that plays.
@MainActor
@Observable
final class NowPlayingService {
    /// Derived from the bridge's latest report, the Source and Collapse on Pause preferences, and the time.
    private(set) var playback: Playback = .stopped
    /// Lyrics per song, once looked up. Kept for the session.
    private(set) var lyrics: [SongKey: LyricsLookup] = [:]
    /// Shuffle, repeat and favorite of the playing app, read while the expanded island shows it.
    private(set) var modes: PlayerModes?
    let outputs = AudioOutputs()
    let animatedArtwork = AnimatedArtwork()

    /// The bridge's latest report, before the Source preference filters it.
    @ObservationIgnored private var latest: Report = .nothing
    @ObservationIgnored private var settings = MusicSettings.current
    @ObservationIgnored private var bridge: Task<Void, Never>?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var lyricsInFlight: Set<SongKey> = []
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?

    /// Non-nil while music should hold the compact island open.
    var activity: ActivityCandidate? { playback.activity }

    /// The playing app when Mentra can script it.
    var scriptablePlayer: ScriptablePlayer? {
        playback.track?.bundleID.flatMap(ScriptablePlayer.init(rawValue:))
    }

    func start() {
        guard bridge == nil else { return }
        outputs.start()
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                                  object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.preferencesChanged() }
        }
        bridge = Task { [weak self] in
            for await report in NowPlayingBridge.reports() {
                self?.latest = report
                self?.update()
            }
            self?.latest = .nothing
            self?.update()
        }
    }

    // MARK: Commands

    func togglePlayPause() { perform(.togglePlayPause) }
    func nextTrack() { perform(.nextTrack) }
    func previousTrack() { perform(.previousTrack) }

    /// Moves the song to `position` and shows it there at once, before the app reports back.
    func seek(to position: TimeInterval) {
        if let player = playerOutsideNowPlaying {
            Task { await PlayerScripting.seek(to: position, on: player) }
        } else {
            MediaRemote.seek(to: position)
            latest = latest.seeking(to: position, at: .now)
            update()
        }
    }

    func performLeftButton(_ button: LeftButton) {
        guard let player = scriptablePlayer else { return }
        Task {
            switch button {
            case .heart: await PlayerScripting.toggleFavorite(of: player)
            case .shuffle: await PlayerScripting.toggleShuffle(of: player)
            case .repeatMode: await PlayerScripting.cycleRepeat(of: player)
            case .hidden: return
            }
            await refreshModes()
        }
    }

    func refreshModes() async {
        guard Prefs.get(Prefs.musicLeftButton) != .hidden, let player = scriptablePlayer else { return }
        let modes = await PlayerScripting.modes(of: player)
        if modes != self.modes { self.modes = modes }
    }

    /// Commands go to the Now Playing app. Under the Spotify or Music source another app can hold Now Playing
    /// while the island shows the chosen one; those commands go to the chosen app by AppleScript instead.
    private func perform(_ command: MediaRemote.Command) {
        if let player = playerOutsideNowPlaying {
            Task { await PlayerScripting.perform(command, on: player) }
        } else {
            MediaRemote.send(command)
        }
    }

    private var playerOutsideNowPlaying: ScriptablePlayer? {
        guard let shown = playback.track?.bundleID, shown != latest.track?.bundleID else { return nil }
        return ScriptablePlayer(rawValue: shown)
    }

    // MARK: State

    /// Re-derives `playback` from the latest report, the preferences and the time. Running it again with
    /// nothing new changes nothing.
    private func update() {
        let now = Date()
        var next = playback
        if settings.source.accepts(latest) {
            next = next.applying(latest, at: now)
        } else if let track = next.track, !settings.source.accepts(track) {
            next = .stopped
        }
        next = next.expired(at: now, linger: settings.collapse.linger)
        let songChanged = next.track?.key != playback.track?.key
        if next != playback { playback = next }
        scheduleExpiry()
        if songChanged {
            lookUpLyrics()
            animatedArtwork.follow(playback.track, enabled: settings.animatedArtwork)
        }
    }

    private func scheduleExpiry() {
        expiry?.cancel()
        guard let deadline = playback.expiry(linger: settings.collapse.linger) else { return }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(deadline.timeIntervalSinceNow, 0)))
            guard !Task.isCancelled else { return }
            self?.update()
        }
    }

    private func preferencesChanged() {
        let current = MusicSettings.current
        guard current != settings else { return }
        settings = current
        update()
        lookUpLyrics()
        animatedArtwork.follow(playback.track, enabled: settings.animatedArtwork)
    }

    private func lookUpLyrics() {
        guard settings.wantsLyrics, let song = playback.track?.key, lyrics[song] == nil,
              !lyricsInFlight.contains(song) else { return }
        lyricsInFlight.insert(song)
        Task {
            let lookup = try? await LRCLIB.lookUp(song)
            lyricsInFlight.remove(song)
            if let lookup { lyrics[song] = lookup }
        }
    }
}

/// The preferences the service itself acts on. The views read the rest.
private struct MusicSettings: Equatable {
    var source: MusicSource
    var collapse: PauseCollapse
    /// Lyrics are fetched when any place that shows them wants them: the music page or the lock screen.
    var wantsLyrics: Bool
    var animatedArtwork: Bool

    static var current: MusicSettings {
        MusicSettings(source: Prefs.get(Prefs.musicSource),
                      collapse: Prefs.get(Prefs.collapseOnPause),
                      wantsLyrics: Prefs.get(Prefs.showLyrics) || Prefs.get(Prefs.lockScreenShowLyrics),
                      animatedArtwork: Prefs.get(Prefs.animatedArtwork))
    }
}
