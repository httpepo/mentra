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
    @ObservationIgnored let hud: HUDService
    @ObservationIgnored let system: SystemMonitors

    /// True while the notch calibration controls are on screen, so the island outlines the closed notch.
    var isCalibrating = false

    init() {
        let overlays = OverlayCenter()
        self.overlays = overlays
        nowPlaying = NowPlayingService()
        agent = AgentService()
        weather = WeatherService()
        hud = HUDService(overlays: overlays)
        system = SystemMonitors(overlays: overlays)
    }

    func start() {
        nowPlaying.start()
        agent.start()
        weather.start()
        hud.start()
        system.start()
    }

    /// The live activity the compact island shows, if any.
    var primaryActivity: LiveActivity? {
        LiveActivity.primary(among: [nowPlaying.activity, agent.activity].compactMap { $0 })
    }
}
