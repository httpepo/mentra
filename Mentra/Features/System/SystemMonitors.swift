import Foundation

/// Placeholder: the System feature replaces this file.
@MainActor
final class SystemMonitors {
    private let overlays: OverlayCenter

    init(overlays: OverlayCenter) {
        self.overlays = overlays
    }

    func start() {}
}

struct PowerEvent: OverlayPayload {
    var percent: Int
    var isCharging: Bool

    var symbolName: String { isCharging ? "battery.100percent.bolt" : "battery.50percent" }
    var title: String { "\(percent)%" }
    var meter: Double? { Double(percent) / 100 }

    static let sample = PowerEvent(percent: 82, isCharging: true)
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
