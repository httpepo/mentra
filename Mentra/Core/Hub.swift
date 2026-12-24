import Foundation
import Observation

/// Owns every service and the shared overlay slot. One per app, shared by all island windows.
@MainActor
@Observable
final class Hub {
    let overlays: OverlayCenter
    let nowPlaying: NowPlayingService
    let agent: AgentService
    let weather: WeatherService
    let shelf: ShelfService
    let lock: LockStateMonitor
    let lockScreen: LockScreenService
    let faceUnlock: FaceUnlockService
    let equalizer: EqualizerService
    let lastFM: LastFMService
    let updates: UpdateService
    @ObservationIgnored let hud: HUDService
    @ObservationIgnored let system: SystemMonitors

    /// True while the notch calibration controls are on screen, so the island outlines the closed notch.
    var isCalibrating = false

    init() {
        let overlays = OverlayCenter()
        self.overlays = overlays
        nowPlaying = NowPlayingService(overlays: overlays)
        agent = AgentService()
        weather = WeatherService()
        shelf = ShelfService()
        let lock = LockStateMonitor()
        self.lock = lock
        lockScreen = LockScreenService(lock: lock, nowPlaying: nowPlaying)
        faceUnlock = FaceUnlockService(lock: lock)
        equalizer = EqualizerService(nowPlaying: nowPlaying)
        lastFM = LastFMService(nowPlaying: nowPlaying)
        updates = UpdateService()
        hud = HUDService(overlays: overlays)
        system = SystemMonitors(overlays: overlays)
    }

    func start() {
        nowPlaying.start()
        agent.start()
        weather.start()
        lock.start()
        lockScreen.start()
        faceUnlock.start()
        equalizer.start()
        lastFM.start()
        updates.start()
        hud.start()
        system.start()
    }

    /// The live activity the compact island shows, if any.
    var primaryActivity: LiveActivity? {
        LiveActivity.primary(among: [nowPlaying.activity, agent.activity].compactMap { $0 })
    }
}
