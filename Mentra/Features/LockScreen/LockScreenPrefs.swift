import AppKit

/// Which display carries the card. There is one card, never one per display.
enum LockScreenDisplay: String, PrefValue, CaseIterable, Identifiable {
    case builtIn, main
    var id: Self { self }

    var title: String {
        switch self {
        case .builtIn: "Built-in Display"
        case .main: "Main Display"
        }
    }

    /// The chosen display. Built-in falls back to the main display when the Mac has none or its lid is closed.
    @MainActor var screen: NSScreen? {
        let builtIn = self == .builtIn ? NSScreen.screens.first(where: \.isBuiltIn) : nil
        return builtIn ?? NSScreen.screens.first
    }
}

extension Prefs {
    static let lockScreenShowCard = PrefKey("lockScreen.showCard", true)
    static let lockScreenDisplay = PrefKey("lockScreen.display", LockScreenDisplay.builtIn)
    /// Points above the card's usual place; negative moves it down. Within `CardGeometry.offsetRange`.
    static let lockScreenOffset = PrefKey("lockScreen.verticalOffset", 0.0)
    static let lockScreenShowLyrics = PrefKey("lockScreen.showLyrics", true)
    static let lockScreenKeepAwake = PrefKey("lockScreen.keepAwake", false)
    static let lockScreenKeepAwakeMinutes = PrefKey("lockScreen.keepAwakeMinutes", 30)
}
