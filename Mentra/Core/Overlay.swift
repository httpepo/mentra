import SwiftUI

/// The facts every overlay payload can answer, so the island can draw any overlay generically
/// (the small badge shown while the island is expanded, and the fallback compact view).
protocol OverlayPayload: Equatable {
    /// SF Symbol for the event, e.g. "speaker.wave.2.fill".
    var symbolName: String { get }
    /// Short label, e.g. "Volume" or "AirPods Pro".
    var title: String { get }
    /// A 0...1 value to draw as a bar, or nil when the event has nothing to measure.
    var meter: Double? { get }
}

/// A transient event the island shows for a moment and then dismisses on its own.
/// Each payload type lives in its feature's folder; this enum only names them.
enum Overlay: Equatable {
    case volume(VolumeEvent)
    case brightness(BrightnessEvent)
    case power(PowerEvent)
    case airPods(AirPodsEvent)
    case focus(FocusEvent)

    enum Kind: String, CaseIterable, Identifiable {
        case volume, brightness, power, airPods, focus
        var id: Self { self }
    }

    var kind: Kind {
        switch self {
        case .volume: .volume
        case .brightness: .brightness
        case .power: .power
        case .airPods: .airPods
        case .focus: .focus
        }
    }

    var payload: any OverlayPayload {
        switch self {
        case .volume(let event): event
        case .brightness(let event): event
        case .power(let event): event
        case .airPods(let event): event
        case .focus(let event): event
        }
    }
}

extension Overlay.Kind {
    var title: String {
        switch self {
        case .volume: "Volume"
        case .brightness: "Brightness"
        case .power: "Battery"
        case .airPods: "AirPods"
        case .focus: "Focus"
        }
    }

    var symbolName: String {
        switch self {
        case .volume: "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        case .power: "battery.100percent.bolt"
        case .airPods: "airpods.pro"
        case .focus: "moon.fill"
        }
    }

    /// Seconds the overlay stays after its latest update. Holding a key keeps refreshing it.
    var duration: TimeInterval {
        switch self {
        case .volume, .brightness: 1.6
        case .power, .focus: 2.6
        case .airPods: 4.0
        }
    }

    /// How big the island grows to show this kind.
    var islandSize: IslandSize {
        switch self {
        case .airPods: .medium
        case .volume, .brightness, .power, .focus: .compact
        }
    }

    /// Whether the overlay still shows while a Focus mode is on, unless the user changes it.
    var showsDuringFocusByDefault: Bool {
        switch self {
        case .volume, .brightness, .focus: true
        case .power, .airPods: false
        }
    }
}

extension Prefs {
    static func overlayEnabled(_ kind: Overlay.Kind) -> PrefKey<Bool> {
        PrefKey("overlay.\(kind.rawValue).enabled", true)
    }

    static func overlayDuringFocus(_ kind: Overlay.Kind) -> PrefKey<Bool> {
        PrefKey("overlay.\(kind.rawValue).duringFocus", kind.showsDuringFocusByDefault)
    }
}

extension Overlay {
    /// One example of every overlay, for the Debug menu's previews.
    static let samples: [Overlay] = [
        .volume(.sample), .brightness(.sample), .power(.sample), .airPods(.sample), .focus(.sample),
    ]
}
