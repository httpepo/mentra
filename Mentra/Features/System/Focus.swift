import Foundation

/// Whether a Focus mode is on, as donotdisturbd reports it.
enum FocusStatus: Equatable {
    case off
    case on(modeIdentifier: String)
}

/// The system colors Focus modes are tinted with, under the names donotdisturbd uses.
enum FocusTint: String {
    case red = "systemRedColor"
    case orange = "systemOrangeColor"
    case yellow = "systemYellowColor"
    case green = "systemGreenColor"
    case mint = "systemMintColor"
    case teal = "systemTealColor"
    case cyan = "systemCyanColor"
    case blue = "systemBlueColor"
    case indigo = "systemIndigoColor"
    case purple = "systemPurpleColor"
    case pink = "systemPinkColor"
    case brown = "systemBrownColor"
    case gray = "systemGrayColor"

    init(colorName: String) {
        self = FocusTint(rawValue: colorName) ?? .indigo
    }
}

/// How the island draws one Focus mode.
struct FocusMode: Equatable {
    var identifier: String
    var name: String
    var symbolName: String
    var tint: FocusTint
}

extension FocusMode {
    /// Apple's built-in modes. Do Not Disturb, Sleep and Reduce Interruptions match this Mac's log;
    /// the rest follow the same naming. The log's own descriptions replace these at run time.
    static let builtIn: [String: FocusMode] = Dictionary(uniqueKeysWithValues: [
        FocusMode(identifier: "com.apple.donotdisturb.mode.default", name: "Do Not Disturb", symbolName: "moon.fill", tint: .indigo),
        FocusMode(identifier: "com.apple.sleep.sleep-mode", name: "Sleep", symbolName: "bed.double.fill", tint: .mint),
        FocusMode(identifier: "com.apple.focus.personal-time", name: "Personal", symbolName: "person.fill", tint: .purple),
        FocusMode(identifier: "com.apple.focus.work", name: "Work", symbolName: "lanyardcard.fill", tint: .cyan),
        FocusMode(identifier: "com.apple.donotdisturb.mode.driving", name: "Driving", symbolName: "car.fill", tint: .blue),
        FocusMode(identifier: "com.apple.focus.fitness", name: "Fitness", symbolName: "figure.run", tint: .green),
        FocusMode(identifier: "com.apple.focus.gaming", name: "Gaming", symbolName: "gamecontroller.fill", tint: .blue),
        FocusMode(identifier: "com.apple.focus.mindfulness", name: "Mindfulness", symbolName: "brain.head.profile", tint: .teal),
        FocusMode(identifier: "com.apple.focus.reading", name: "Reading", symbolName: "book.fill", tint: .orange),
        FocusMode(identifier: "com.apple.focus.reduce-interruptions", name: "Reduce Interruptions", symbolName: "moon.fill", tint: .indigo),
    ].map { ($0.identifier, $0) })

    /// A mode nothing describes, named from its identifier: "com.apple.focus.study-time" becomes "Study Time".
    init(unknownIdentifier identifier: String) {
        let last = identifier.split(separator: ".").last.map(String.init) ?? identifier
        let words = last.split { $0 == "-" || $0 == "_" }.filter { $0.lowercased() != "mode" }
        let readable = UUID(uuidString: last) == nil && !words.isEmpty
        self.init(identifier: identifier,
                  name: readable ? words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ") : "Focus",
                  symbolName: "moon.fill",
                  tint: .indigo)
    }
}

/// Every mode the app can name: the built-in table, overlaid by what the user's own setup says.
struct FocusModes {
    private var known = FocusMode.builtIn

    /// Later descriptions of the same mode replace earlier ones.
    mutating func learn(_ modes: [FocusMode]) {
        for mode in modes { known[mode.identifier] = mode }
    }

    func mode(for identifier: String) -> FocusMode {
        known[identifier] ?? FocusMode(unknownIdentifier: identifier)
    }
}

struct FocusEvent: OverlayPayload {
    var mode: FocusMode
    var isOn: Bool

    var symbolName: String { mode.symbolName }
    var title: String { isOn ? mode.name : "\(mode.name) Off" }
    var meter: Double? { nil }

    static let sample = FocusEvent(mode: FocusModes().mode(for: "com.apple.donotdisturb.mode.default"), isOn: true)
}

/// The overlay a Focus change deserves, or nil. Without a `previous` status (at launch) nothing shows.
func focusOverlay(previous: FocusStatus?, current: FocusStatus, modes: FocusModes) -> FocusEvent? {
    guard let previous, previous != current else { return nil }
    switch (previous, current) {
    case (_, .on(let identifier)): return FocusEvent(mode: modes.mode(for: identifier), isOn: true)
    case (.on(let identifier), .off): return FocusEvent(mode: modes.mode(for: identifier), isOn: false)
    case (.off, .off): return nil
    }
}

/// Reads the Focus status from a donotdisturbd log line such as
/// `Delivering active mode update: pid=1113, activeModeIdentifier=com.apple.sleep.sleep-mode, connection=…`.
/// `(null)` means Focus turned off. Lines that are not active mode updates return nil.
func focusStatus(inLogLine line: String) -> FocusStatus? {
    guard line.range(of: "active mode update", options: .caseInsensitive) != nil,
          let key = line.range(of: "activeModeIdentifier") else { return nil }
    let rest = line[key.upperBound...].drop { $0 == " " }
    guard let separator = rest.first, separator == "=" || separator == ":" else { return nil }
    let value = rest.dropFirst().drop { $0 == " " }.prefix { !",;> \t".contains($0) }
    if value.isEmpty { return nil }
    return value == "(null)" ? .off : .on(modeIdentifier: String(value))
}

/// Reads every mode description in a donotdisturbd log line, such as
/// `<DNDMode: 0x…; name: Sleep; modeIdentifier: com.apple.sleep.sleep-mode; symbolImageName: bed.double.fill; tintColorName: systemMintColor; …>`.
/// The log cuts long lines short, so a description counts only when all four fields arrived whole.
func focusModes(inLogLine line: String) -> [FocusMode] {
    line.components(separatedBy: "<DNDMode:").dropFirst().compactMap { description in
        var fields: [String: String] = [:]
        // A field is whole when a ';' follows it, so the last piece is dropped.
        for field in description.prefix(while: { $0 != ">" }).split(separator: ";", omittingEmptySubsequences: false).dropLast() {
            guard let colon = field.firstIndex(of: ":") else { continue }
            fields[field[..<colon].trimmingCharacters(in: .whitespaces)] =
                field[field.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard let identifier = fields["modeIdentifier"], let name = fields["name"],
              let symbolName = fields["symbolImageName"], let tint = fields["tintColorName"],
              !identifier.isEmpty, !name.isEmpty, !symbolName.isEmpty else { return nil }
        return FocusMode(identifier: identifier, name: name, symbolName: symbolName, tint: FocusTint(colorName: tint))
    }
}

/// Reads the user's modes from ~/Library/DoNotDisturb/DB/ModeConfigurations.json,
/// which is readable only with Full Disk Access. Returns no modes for anything it does not recognize.
func focusModes(inConfiguration data: Data) -> [FocusMode] {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let records = root["data"] as? [[String: Any]] else { return [] }
    return records.flatMap { record -> [FocusMode] in
        guard let configurations = record["modeConfigurations"] as? [String: Any] else { return [] }
        return configurations.compactMap { key, value in
            guard let mode = (value as? [String: Any])?["mode"] as? [String: Any],
                  let name = mode["name"] as? String, !name.isEmpty else { return nil }
            let identifier = mode["modeIdentifier"] as? String ?? key
            let fallback = FocusModes().mode(for: identifier)
            return FocusMode(identifier: identifier,
                             name: name,
                             symbolName: mode["symbolImageName"] as? String ?? fallback.symbolName,
                             tint: (mode["tintColorName"] as? String).map(FocusTint.init(colorName:)) ?? fallback.tint)
        }
    }
}
