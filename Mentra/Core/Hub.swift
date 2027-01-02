import Foundation
import Observation

@MainActor
@Observable
final class Hub {
    let overlays: OverlayCenter
    let nowPlaying: NowPlayingService
    let agent: AgentService
    let weather: WeatherService
    let shelf: ShelfService
    let clipboard: ClipboardService
    let calendar: CalendarService
    let lock: LockStateMonitor
    let lockScreen: LockScreenService
    let faceUnlock: FaceUnlockService
    let equalizer: EqualizerService
    let lastFM: LastFMService
    let updates: UpdateService
    @ObservationIgnored let hud: HUDService
    @ObservationIgnored let system: SystemMonitors

    init() {
        let overlays = OverlayCenter()
        self.overlays = overlays
        nowPlaying = NowPlayingService(overlays: overlays)
        agent = AgentService()
        weather = WeatherService()
        shelf = ShelfService()
        clipboard = ClipboardService()
        calendar = CalendarService()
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
        clipboard.start()
        calendar.start()
        lock.start()
        lockScreen.start()
        faceUnlock.start()
        equalizer.start()
        lastFM.start()
        updates.start()
        hud.start()
        system.start()
    }

    var primaryActivity: LiveActivity? {
        LiveActivity.primary(among: [nowPlaying.activity, agent.activity, calendar.activity].compactMap { $0 })
    }
}
