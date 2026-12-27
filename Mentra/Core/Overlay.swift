import SwiftUI

protocol OverlayPayload: Equatable {
    var symbolName: String { get }
    var title: String { get }
    var meter: Double? { get }
    var endsAt: Date? { get }
}

extension OverlayPayload {
    var endsAt: Date? { nil }
}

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

    var duration: TimeInterval {
        switch self {
        case .volume, .brightness: 1.6
        case .power, .focus: 2.6
        case .airPods: 4.0
        case .upNext: UpNextPreview.lead
        }
    }

    var islandSize: IslandSize {
        switch self {
        case .airPods, .upNext: .medium
        case .volume, .brightness, .power, .focus: .hud
        }
    }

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
    static var samples: [Overlay] {
        [.volume(.sample), .brightness(.sample), .power(.sample), .airPods(.sample), .focus(.sample), .upNext(.sample)]
    }
}
