import Foundation

/// Watches the battery, Bluetooth headphones and Focus, and posts their overlays.
@MainActor
final class SystemMonitors {
    private let power: PowerMonitor
    private let airPods: AirPodsMonitor
    private let focus: FocusMonitor

    init(overlays: OverlayCenter) {
        power = PowerMonitor(overlays: overlays)
        airPods = AirPodsMonitor(overlays: overlays)
        focus = FocusMonitor(overlays: overlays)
    }

    func start() {
        power.start()
        airPods.start()
        focus.start()
    }
}
