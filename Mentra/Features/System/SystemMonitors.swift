import Foundation

/// Watches the battery, Bluetooth headphones and Focus, and posts their overlays.
@MainActor
final class SystemMonitors {
    private let power: PowerMonitor

    init(overlays: OverlayCenter) {
        power = PowerMonitor(overlays: overlays)
    }

    func start() {
        power.start()
    }
}

struct AirPodsEvent: OverlayPayload {
    var name: String

    var symbolName: String { "airpods.pro" }
    var title: String { name }
    var meter: Double? { nil }

    static let sample = AirPodsEvent(name: "AirPods Pro")
}

struct FocusEvent: OverlayPayload {
    var name: String
    var isOn: Bool

    var symbolName: String { "moon.fill" }
    var title: String { isOn ? name : "\(name) Off" }
    var meter: Double? { nil }

    static let sample = FocusEvent(name: "Do Not Disturb", isOn: true)
}
