import Foundation

/// The equalizer's six bands, low to high. A band's shape and frequency are fixed; the user sets its gain.
enum EQBand: Int, CaseIterable, Identifiable {
    case sub, bass, lowMid, mid, presence, air

    var id: Self { self }

    var shape: BandShape {
        switch self {
        case .sub: .lowShelf
        case .air: .highShelf
        case .bass, .lowMid, .mid, .presence: .peak
        }
    }

    /// The center of a peak, or the frequency where a shelf reaches half its gain, in hertz.
    var frequency: Double {
        switch self {
        case .sub: 60
        case .bass: 150
        case .lowMid: 400
        case .mid: 1000
        case .presence: 3000
        case .air: 10000
        }
    }

    var label: String {
        switch self {
        case .sub: "60"
        case .bass: "150"
        case .lowMid: "400"
        case .mid: "1k"
        case .presence: "3k"
        case .air: "10k"
        }
    }
}

enum BandShape {
    case lowShelf, peak, highShelf
}

/// One gain in decibels per band, each within `EQGains.range`.
struct EQGains: Equatable {
    static let range: ClosedRange<Double> = -12...12
    static let flat = EQGains(sub: 0, bass: 0, lowMid: 0, mid: 0, presence: 0, air: 0)

    private var values: [Double]

    init(sub: Double, bass: Double, lowMid: Double, mid: Double, presence: Double, air: Double) {
        values = [sub, bass, lowMid, mid, presence, air].map(Self.clamped)
    }

    /// Nil unless `values` holds one finite gain per band. Gains outside the range are clamped.
    init?(_ values: [Double]) {
        guard values.count == EQBand.allCases.count, values.allSatisfy(\.isFinite) else { return nil }
        self.values = values.map(Self.clamped)
    }

    subscript(band: EQBand) -> Double {
        get { values[band.rawValue] }
        set { values[band.rawValue] = Self.clamped(newValue) }
    }

    /// The gains in band order.
    var decibels: [Double] { values }

    private static func clamped(_ gain: Double) -> Double {
        min(max(gain, range.lowerBound), range.upperBound)
    }
}

enum EQPreset: String, CaseIterable, Identifiable {
    case flat, bassBoost, vocal, treble, loudness, lateNight

    var id: Self { self }

    var title: String {
        switch self {
        case .flat: "Flat"
        case .bassBoost: "Bass Boost"
        case .vocal: "Vocal"
        case .treble: "Treble"
        case .loudness: "Loudness"
        case .lateNight: "Late Night"
        }
    }

    var gains: EQGains {
        switch self {
        case .flat: .flat
        case .bassBoost: EQGains(sub: 6, bass: 4, lowMid: 1, mid: 0, presence: 0, air: 0)
        case .vocal: EQGains(sub: -3, bass: -2, lowMid: 0, mid: 2, presence: 4, air: 1)
        case .treble: EQGains(sub: 0, bass: 0, lowMid: 0, mid: 1, presence: 3, air: 6)
        // Ears lose the lows and highs first at low volume, so lift both ends.
        case .loudness: EQGains(sub: 6, bass: 3, lowMid: 0, mid: -1, presence: 1, air: 4)
        // Less boom through the walls, clearer dialogue at low volume.
        case .lateNight: EQGains(sub: -6, bass: -3, lowMid: 0, mid: 2, presence: 3, air: -1)
        }
    }
}

/// A preset follows the preset's definition. Moving any band makes the curve custom.
enum EQCurve: Equatable {
    case preset(EQPreset)
    case custom(EQGains)

    var gains: EQGains {
        switch self {
        case .preset(let preset): preset.gains
        case .custom(let gains): gains
        }
    }

    var preset: EQPreset? {
        if case .preset(let preset) = self { preset } else { nil }
    }

    func setting(_ band: EQBand, to gain: Double) -> EQCurve {
        var gains = self.gains
        gains[band] = gain
        return .custom(gains)
    }
}

/// Whose curve the settings pane edits.
enum CurveOwner: Hashable {
    case defaultCurve
    case app(bundleID: String)
}

/// The default curve, and the curves the user gave individual apps. An app without its own curve uses the default.
struct EQProfiles: Equatable {
    var defaultCurve: EQCurve = .preset(.flat)
    var appCurves: [String: EQCurve] = [:]

    func curve(forApp bundleID: String) -> EQCurve {
        appCurves[bundleID] ?? defaultCurve
    }

    func curve(for owner: CurveOwner) -> EQCurve {
        switch owner {
        case .defaultCurve: defaultCurve
        case .app(let bundleID): curve(forApp: bundleID)
        }
    }

    func hasOwnCurve(_ owner: CurveOwner) -> Bool {
        guard case .app(let bundleID) = owner else { return true }
        return appCurves[bundleID] != nil
    }

    mutating func set(_ curve: EQCurve, for owner: CurveOwner) {
        switch owner {
        case .defaultCurve: defaultCurve = curve
        case .app(let bundleID): appCurves[bundleID] = curve
        }
    }

    /// The default curve goes back to Flat; an app goes back to using the default.
    mutating func reset(_ owner: CurveOwner) {
        switch owner {
        case .defaultCurve: defaultCurve = .preset(.flat)
        case .app(let bundleID): appCurves[bundleID] = nil
        }
    }
}

// MARK: - JSON

extension EQCurve: Codable {
    private enum CodingKeys: String, CodingKey {
        case preset, gains
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let name = try container.decodeIfPresent(String.self, forKey: .preset) {
            guard let preset = EQPreset(rawValue: name) else {
                throw DecodingError.dataCorruptedError(forKey: .preset, in: container, debugDescription: "Unknown preset \(name)")
            }
            self = .preset(preset)
        } else {
            let values = try container.decode([Double].self, forKey: .gains)
            guard let gains = EQGains(values) else {
                throw DecodingError.dataCorruptedError(forKey: .gains, in: container, debugDescription: "Expected one gain per band")
            }
            self = .custom(gains)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .preset(let preset): try container.encode(preset.rawValue, forKey: .preset)
        case .custom(let gains): try container.encode(gains.decibels, forKey: .gains)
        }
    }
}

extension EQProfiles {
    /// The profiles stored as `json`. A curve this version cannot read is skipped rather than failing the whole
    /// document, so one bad entry never costs the user every other curve.
    init(json: String) {
        guard let stored = try? JSONDecoder().decode(StoredProfiles.self, from: Data(json.utf8)) else { return }
        defaultCurve = stored.defaultCurve?.curve ?? .preset(.flat)
        appCurves = (stored.appCurves ?? [:]).compactMapValues(\.curve)
    }

    var json: String {
        let stored = StoredProfiles(defaultCurve: StoredCurve(curve: defaultCurve),
                                    appCurves: appCurves.mapValues { StoredCurve(curve: $0) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(stored)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}

private struct StoredProfiles: Codable {
    var defaultCurve: StoredCurve?
    var appCurves: [String: StoredCurve]?

    enum CodingKeys: String, CodingKey {
        case defaultCurve = "default"
        case appCurves = "apps"
    }
}

/// A curve that decodes to nil instead of throwing.
private struct StoredCurve: Codable {
    var curve: EQCurve?

    init(curve: EQCurve) {
        self.curve = curve
    }

    init(from decoder: Decoder) throws {
        curve = try? EQCurve(from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        try curve?.encode(to: encoder)
    }
}
