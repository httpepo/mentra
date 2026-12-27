import AppKit
import Observation

@MainActor
@Observable
final class NowPlayingService {
    private(set) var playback: Playback = .stopped
    private(set) var lyrics: [SongKey: LyricsLookup] = [:]
    private(set) var modes = PlayerModes()
    private(set) var upNext: UpNext?
    let outputs = AudioOutputs()
    let animatedArtwork = AnimatedArtwork()
    @ObservationIgnored private let overlays: OverlayCenter

    @ObservationIgnored private var latest: Report = .nothing
    @ObservationIgnored private var settings = MusicSettings.current
    @ObservationIgnored private var scripted: (player: ScriptablePlayer, modes: PlayerModes)?
    @ObservationIgnored private var requestedModes: PlayerModes?
    @ObservationIgnored private var confirmation: Task<Void, Never>?
    @ObservationIgnored private var bridge: Task<Void, Never>?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var upNextPost: Task<Void, Never>?
    @ObservationIgnored private var previewedSong: SongKey?
    @ObservationIgnored private var lyricsInFlight: Set<SongKey> = []
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?
    #if DEBUG
    @ObservationIgnored private var debugEdits: (song: SongKey, edits: [String: (inout Track) -> Void])?
    #endif

    init(overlays: OverlayCenter) {
        self.overlays = overlays
    }

    var activity: ActivityCandidate? { playback.activity }

    var scriptablePlayer: ScriptablePlayer? {
        playback.track?.bundleID.flatMap(ScriptablePlayer.init(rawValue:))
    }

    var repeatModes: [RepeatMode] {
        scriptablePlayer?.repeatModes ?? RepeatMode.allCases
    }

    var playerApp: String {
        playback.track?.bundleID ?? Prefs.get(Prefs.defaultPlayer).rawValue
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
                self?.receive(report)
            }
            self?.receive(.nothing)
        }
    }

    func togglePlayPause() { perform(.togglePlayPause) }
    func nextTrack() { perform(.nextTrack) }
    func previousTrack() { perform(.previousTrack) }

    func openPlayerApp() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: playerApp) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: app, configuration: configuration)
    }

    func seek(to position: TimeInterval) {
        if let player = playerOutsideNowPlaying {
            Task { await PlayerScripting.seek(to: position, on: player) }
        } else {
            MediaRemote.seek(to: position)
            latest = latest.seeking(to: position, at: .now)
            update()
        }
    }

    func perform(_ command: QueueCommand) {
        guard let shown = shownQueue, shown.abilities.contains(command.ability),
              MediaRemote.send(command, current: playback.track?.itemID) else { return }
        latest = latest.applying(command)
        update()
    }

    func toggleShuffle() { perform(.shuffle(modes.shuffle != true)) }
    func toggleFavorite() { perform(.favorite(modes.favorited != true)) }
    func cycleRepeat() { perform(.repeatMode((modes.repeatMode ?? .off).next(among: repeatModes))) }

    func perform(_ command: ModeCommand) {
        guard modes.offers(command) else { return }
        let appPicksKindOfShuffle = command == .shuffle(true) && scriptedModes != nil
        let isSent = !appPicksKindOfShuffle && publishedModes.offers(command) && MediaRemote.send(command)
        let player = isSent ? nil : scriptablePlayer
        requestedModes = modes.applying(command)
        update()
        confirmation?.cancel()
        confirmation = Task {
            if let player { await PlayerScripting.perform(command, on: player) }
            try? await Task.sleep(for: Self.timeToConfirm)
            guard !Task.isCancelled else { return }
            requestedModes = nil
            update()
            if scriptedModes != nil { await refreshModes() }
        }
    }

    func refreshModes() async {
        guard Prefs.get(Prefs.musicLeftButtons) != .hidden, let player = scriptablePlayer else { return }
        scripted = await PlayerScripting.modes(of: player).map { (player, $0) }
        update()
    }

    private static let timeToConfirm = Duration.seconds(3)

    private var publishedModes: PlayerModes {
        guard scriptablePlayer != .spotify, playerOutsideNowPlaying == nil else { return PlayerModes() }
        return playback.track?.publishedModes ?? PlayerModes()
    }

    private var scriptedModes: PlayerModes? {
        scripted?.player == scriptablePlayer ? scripted?.modes : nil
    }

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

    private var shownQueue: UpNext? {
        guard let track = playback.track, latest.track == track else { return nil }
        return latest.upNext
    }

    private func receive(_ report: Report) {
        latest = report
        #if DEBUG
        if let debugEdits, report.track?.key == debugEdits.song {
            latest = report.editingTrack { track in debugEdits.edits.values.forEach { $0(&track) } }
        } else {
            debugEdits = nil
        }
        #endif
        update()
    }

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
        let queue = shownQueue
        if queue != upNext { upNext = queue }
        if songChanged { requestedModes = nil }
        let modes = requestedModes ?? publishedModes.filled(from: scriptedModes ?? PlayerModes())
        if modes != self.modes { self.modes = modes }
        if scriptedModes != nil { scripted?.modes = modes }
        scheduleExpiry()
        planUpNextPreview(songChanged: songChanged)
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

    private func planUpNextPreview(songChanged: Bool) {
        upNextPost?.cancel()
        if songChanged || !playback.isPlaying { overlays.dismiss(.upNext) }
        guard let track = playback.track, track.key != previewedSong, let next = upNext?.items.first,
              let schedule = UpNextPreview.schedule(for: playback, at: .now) else { return }
        let preview = UpNextPreview(song: next, after: track, handover: schedule.end)
        upNextPost = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(schedule.start.timeIntervalSinceNow, 0)))
            guard let self, !Task.isCancelled, schedule.end.timeIntervalSinceNow >= UpNextPreview.shortest else { return }
            previewedSong = track.key
            overlays.post(.upNext(preview))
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

private struct MusicSettings: Equatable {
    var source: MusicSource
    var collapse: PauseCollapse
    var wantsLyrics: Bool
    var animatedArtwork: Bool

    static var current: MusicSettings {
        MusicSettings(source: Prefs.get(Prefs.musicSource),
                      collapse: Prefs.get(Prefs.collapseOnPause),
                      wantsLyrics: Prefs.get(Prefs.showLyrics) || Prefs.get(Prefs.lockScreenShowLyrics),
                      animatedArtwork: Prefs.get(Prefs.animatedArtwork))
    }
}

#if DEBUG
extension NowPlayingService {
    func debugEditShownSong(_ name: String, _ edit: @escaping (inout Track) -> Void) {
        guard let song = latest.track?.key, song == playback.track?.key else { return }
        var edits: [String: (inout Track) -> Void] = [:]
        if let debugEdits, debugEdits.song == song { edits = debugEdits.edits }
        edits[name] = edit
        debugEdits = (song, edits)
        receive(latest)
    }
}

private extension Report {
    func editingTrack(_ edit: (inout Track) -> Void) -> Report {
        guard case .track(var track, let isPlaying, let upNext) = self else { return self }
        edit(&track)
        return .track(track, isPlaying: isPlaying, upNext: upNext)
    }
}
#endif
