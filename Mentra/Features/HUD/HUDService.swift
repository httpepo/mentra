import Foundation

/// Placeholder: the HUD feature replaces this file.
@MainActor
final class HUDService {
    private let overlays: OverlayCenter

    init(overlays: OverlayCenter) {
        self.overlays = overlays
    }

    func start() {}
}

struct VolumeEvent: OverlayPayload {
    var level: Double
    var isMuted: Bool

    var symbolName: String { isMuted || level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill" }
    var title: String { "Volume" }
    var meter: Double? { isMuted ? 0 : level }

    static let sample = VolumeEvent(level: 0.6, isMuted: false)
}

struct BrightnessEvent: OverlayPayload {
    var level: Double

    var symbolName: String { "sun.max.fill" }
    var title: String { "Brightness" }
    var meter: Double? { level }

    static let sample = BrightnessEvent(level: 0.75)
}
