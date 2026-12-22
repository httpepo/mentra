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
    /// When the event is over, for a payload that knows, such as the handover an Up Next preview counts down to.
    /// The overlay leaves then if its kind's duration runs longer.
    var endsAt: Date? { get }
}

extension OverlayPayload {
    var endsAt: Date? { nil }
}

/// A transient event the island shows for a moment and then dismisses on its own.
/// Each payload type lives in its feature's folder; this enum only names them.
enum Overlay: Equatable {
    case volume(VolumeEvent)
    case brightness(BrightnessEvent)
    case power(PowerEvent)
    case airPods(AirPodsEvent)
    case focus(FocusEvent)
    case upNext(UpNextPreview)

    enum Kind: String, CaseIterable, Identifiable {
        case volume, brightness, power, airPods, focus, upNext
        var id: Self { self }
    }

    var kind: Kind {
        switch self {
        case .volume: .volume
        case .brightness: .brightness
        case .power: .power
        case .airPods: .airPods
        case .focus: .focus
        case .upNext: .upNext
        }
    }

    var payload: any OverlayPayload {
        switch self {
        case .volume(let event): event
        case .brightness(let event): event
        case .power(let event): event
        case .airPods(let event): event
        case .focus(let event): event
        case .upNext(let preview): preview
        }
    }

    /// Seconds the overlay stays when posted at `now`: its kind's duration, or less when its payload ends sooner.
    func lifetime(postedAt now: Date) -> TimeInterval {
        min(kind.duration, payload.endsAt.map { max($0.timeIntervalSince(now), 0) } ?? .infinity)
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
        case .upNext: "Up Next"
        }
    }

    var symbolName: String {
        switch self {
        case .volume: "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        case .power: "battery.100percent.bolt"
        case .airPods: "airpods.pro"
        case .focus: "moon.fill"
        case .upNext: UpNextPreview.symbol
        }
    }

    /// Seconds the overlay stays after its latest update. Holding a key keeps refreshing it.
    var duration: TimeInterval {
        switch self {
        case .volume, .brightness: 1.6
        case .power, .focus: 2.6
        case .airPods: 4.0
        case .upNext: UpNextPreview.lead
        }
    }

    /// How big the island grows to show this kind.
    var islandSize: IslandSize {
        switch self {
        case .airPods, .upNext: .medium
        case .volume, .brightness, .power, .focus: .hud
        }
    }

    /// Whether the overlay still shows while a Focus mode is on, unless the user changes it.
    var showsDuringFocusByDefault: Bool {
        switch self {
        case .volume, .brightness, .focus: true
        case .power, .airPods, .upNext: false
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
    /// One example of every overlay, for the Debug menu's previews. Made on each read, so the Up Next sample
    /// counts down from that moment.
    static var samples: [Overlay] {
        [.volume(.sample), .brightness(.sample), .power(.sample), .airPods(.sample), .focus(.sample), .upNext(.sample)]
    }
}
