import SwiftUI

/// One user preference: the UserDefaults key it lives under and the value it has until the user changes it.
/// Declare each preference once, as a `static let` on `Prefs`, and read it everywhere through that declaration.
struct PrefKey<Value: PrefValue> {
    let name: String
    let defaultValue: Value

    init(_ name: String, _ defaultValue: Value) {
        self.name = name
        self.defaultValue = defaultValue
    }
}

/// A type a preference can hold. Enums opt in by declaring a `String` raw value and conforming.
protocol PrefValue {
    init?(storedValue: Any)
    var storedValue: Any { get }
}

extension Bool: PrefValue {
    init?(storedValue: Any) { guard let value = storedValue as? Bool else { return nil }; self = value }
    var storedValue: Any { self }
}

extension Int: PrefValue {
    init?(storedValue: Any) { guard let value = storedValue as? Int else { return nil }; self = value }
    var storedValue: Any { self }
}

extension Double: PrefValue {
    init?(storedValue: Any) { guard let value = storedValue as? Double else { return nil }; self = value }
    var storedValue: Any { self }
}

extension String: PrefValue {
    init?(storedValue: Any) { guard let value = storedValue as? String else { return nil }; self = value }
    var storedValue: Any { self }
}

extension PrefValue where Self: RawRepresentable, RawValue == String {
    init?(storedValue: Any) {
        guard let raw = storedValue as? String else { return nil }
        self.init(rawValue: raw)
    }
    var storedValue: Any { rawValue }
}

/// The namespace every preference is declared on. Features add their own keys in an extension in their folder.
enum Prefs {
    static func get<Value>(_ key: PrefKey<Value>) -> Value {
        UserDefaults.standard.object(forKey: key.name).flatMap(Value.init(storedValue:)) ?? key.defaultValue
    }

    static func set<Value>(_ key: PrefKey<Value>, _ value: Value) {
        UserDefaults.standard.set(value.storedValue, forKey: key.name)
    }

    /// Returns every preference to its default. Launch at Login lives in the system, not here, so it is untouched.
    static func resetAll() {
        guard let domain = Bundle.main.bundleIdentifier else { return }
        UserDefaults.standard.removePersistentDomain(forName: domain)
    }
}

extension AppStorage {
    init(_ key: PrefKey<Value>) where Value == Bool { self.init(wrappedValue: key.defaultValue, key.name) }
    init(_ key: PrefKey<Value>) where Value == Int { self.init(wrappedValue: key.defaultValue, key.name) }
    init(_ key: PrefKey<Value>) where Value == Double { self.init(wrappedValue: key.defaultValue, key.name) }
    init(_ key: PrefKey<Value>) where Value == String { self.init(wrappedValue: key.defaultValue, key.name) }
    init(_ key: PrefKey<Value>) where Value: RawRepresentable, Value.RawValue == String {
        self.init(wrappedValue: key.defaultValue, key.name)
    }
}

// MARK: - Island and app preferences

enum ScreenChoice: String, PrefValue, CaseIterable, Identifiable {
    case builtIn, main, all
    var id: Self { self }

    var title: String {
        switch self {
        case .builtIn: "Built-in Display"
        case .main: "Main Display"
        case .all: "All Displays"
        }
    }
}

extension Prefs {
    static let expandOnHover = PrefKey("island.expandOnHover", true)
    static let haptics = PrefKey("island.haptics", true)
    static let hideInFullscreen = PrefKey("island.hideInFullscreen", false)
    static let hideFromScreenCapture = PrefKey("island.hideFromScreenCapture", false)
    static let screens = PrefKey("island.screens", ScreenChoice.builtIn)
    static let notchWidthAdjust = PrefKey("island.notchWidthAdjust", 0.0)
    static let notchHeightAdjust = PrefKey("island.notchHeightAdjust", 0.0)
    static let showNotchOutline = PrefKey("island.showNotchOutline", false)
    static let showMenuBarIcon = PrefKey("app.showMenuBarIcon", true)
    static let keepDisplayAwake = PrefKey("app.keepDisplayAwake", false)
}
