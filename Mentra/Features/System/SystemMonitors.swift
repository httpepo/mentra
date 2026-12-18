import Foundation

/// Watches the battery, Bluetooth headphones and Focus, and posts their overlays.
@MainActor
final class SystemMonitors {
    private let power: PowerMonitor
    private let focus: FocusMonitor

    init(overlays: OverlayCenter) {
        power = PowerMonitor(overlays: overlays)
        focus = FocusMonitor(overlays: overlays)
    }

    func start() {
        power.start()
        focus.start()
    }
}

struct AirPodsEvent: OverlayPayload {
    var name: String

    var symbolName: String { "airpods.pro" }
    var title: String { name }
    var meter: Double? { nil }

    static let sample = AirPodsEvent(name: "AirPods Pro")
}
