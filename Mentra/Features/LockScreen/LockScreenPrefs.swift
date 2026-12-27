import AppKit

enum LockScreenDisplay: String, PrefValue, CaseIterable, Identifiable {
    case builtIn, main
    var id: Self { self }

    var title: String {
        switch self {
        case .builtIn: "Built-in Display"
        case .main: "Main Display"
        }
    }

    @MainActor var screen: NSScreen? {
        let builtIn = self == .builtIn ? NSScreen.screens.first(where: \.isBuiltIn) : nil
        return builtIn ?? NSScreen.screens.first
    }
}

extension Prefs {
    static let lockScreenShowCard = PrefKey("lockScreen.showCard", true)
    static let lockScreenDisplay = PrefKey("lockScreen.display", LockScreenDisplay.builtIn)
    static let lockScreenOffset = PrefKey("lockScreen.verticalOffset", 0.0)
    static let lockScreenShowLyrics = PrefKey("lockScreen.showLyrics", true)
    static let lockScreenKeepAwake = PrefKey("lockScreen.keepAwake", false)
    static let lockScreenKeepAwakeMinutes = PrefKey("lockScreen.keepAwakeMinutes", 30)
}
