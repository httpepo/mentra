import Foundation

/// Watches the battery, Bluetooth headphones, Focus and the screen lock, and posts their overlays and sounds.
@MainActor
final class SystemMonitors {
    private let power: PowerMonitor
    private let airPods: AirPodsMonitor
    private let focus: FocusMonitor
    private let lockSounds = LockSounds()

    init(overlays: OverlayCenter) {
        power = PowerMonitor(overlays: overlays)
        airPods = AirPodsMonitor(overlays: overlays)
        focus = FocusMonitor(overlays: overlays)
    }

    func start() {
        power.start()
        airPods.start()
        focus.start()
        lockSounds.start()
    }
}
