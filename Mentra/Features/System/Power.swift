import Foundation
import IOKit.ps

/// One reading of the Mac's internal battery.
struct BatterySnapshot: Equatable {
    /// Charge from 0 to 100.
    var percent: Int
    /// True while a power adapter supplies the Mac.
    var isPluggedIn: Bool
    var isCharging: Bool
    /// True once the system reports the battery full.
    var isCharged: Bool
    /// Minutes until full while charging, or until empty on battery. Nil while the system is still estimating.
    var minutesRemaining: Int?

    var isFull: Bool { isCharged || percent >= 100 }

    /// Levels at or below this count as low.
    static let lowPercent = 20
}

extension BatterySnapshot {
    /// Reads the internal battery from IOKit, or returns nil on a Mac without one.
    static func readInternal() -> BatterySnapshot? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            if let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
               let battery = BatterySnapshot(powerSource: description) {
                return battery
            }
        }
        return nil
    }

    /// Parses one IOKit power source description. Returns nil unless it describes a present internal battery.
    init?(powerSource description: [String: Any]) {
        guard description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              description[kIOPSIsPresentKey] as? Bool ?? true,
              let current = description[kIOPSCurrentCapacityKey] as? Int,
              let capacity = description[kIOPSMaxCapacityKey] as? Int, capacity > 0 else { return nil }
        percent = min(max(Int((Double(current) * 100 / Double(capacity)).rounded()), 0), 100)
        isPluggedIn = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
        isCharged = description[kIOPSIsChargedKey] as? Bool ?? false
        let minutes: Int?
        if isCharging {
            minutes = description[kIOPSTimeToFullChargeKey] as? Int
        } else if !isPluggedIn {
            minutes = description[kIOPSTimeToEmptyKey] as? Int
        } else {
            minutes = nil
        }
        minutesRemaining = minutes.flatMap { $0 > 0 ? $0 : nil }
    }
}

struct PowerEvent: OverlayPayload {
    enum Reason: Equatable {
        case pluggedIn, unplugged, low, charged
    }

    var reason: Reason
    var battery: BatterySnapshot

    /// The short line under the percentage.
    var status: String {
        switch reason {
        case .pluggedIn: battery.isCharging ? "Charging" : battery.isFull ? "Charged" : "Plugged In"
        case .unplugged: "On Battery"
        case .low: battery.minutesRemaining.map { "\(Self.duration(minutes: $0)) left" } ?? "Low Battery"
        case .charged: "Charged"
        }
    }

    var symbolName: String {
        if battery.isCharging { return "battery.100percent.bolt" }
        switch battery.percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    var title: String { "\(battery.percent)%" }
    var meter: Double? { Double(battery.percent) / 100 }

    /// Levels that show the low battery overlay as the battery drains past them.
    static let lowThresholds = [BatterySnapshot.lowPercent, 10]

    static let sample = PowerEvent(
        reason: .pluggedIn,
        battery: BatterySnapshot(percent: 82, isPluggedIn: true, isCharging: true, isCharged: false, minutesRemaining: 48)
    )

    static func duration(minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(minutes / 60)h \(minutes % 60)m"
    }
}

/// The overlay a battery change deserves, or nil.
/// The first reading (no `previous`) and Macs without a battery (no `current`) never show one.
func powerOverlay(previous: BatterySnapshot?, current: BatterySnapshot?) -> PowerEvent? {
    guard let previous, let current else { return nil }
    if current.isPluggedIn != previous.isPluggedIn {
        return PowerEvent(reason: current.isPluggedIn ? .pluggedIn : .unplugged, battery: current)
    }
    if current.isPluggedIn {
        return current.isFull && !previous.isFull ? PowerEvent(reason: .charged, battery: current) : nil
    }
    let crossedThreshold = PowerEvent.lowThresholds.contains { previous.percent > $0 && current.percent <= $0 }
    return crossedThreshold ? PowerEvent(reason: .low, battery: current) : nil
}
