import AppKit

/// Keeps one island window on each screen the user chose, and none elsewhere.
@MainActor
final class IslandManager {
    private let hub: Hub
    private var controllers: [CGDirectDisplayID: IslandWindowController] = [:]

    init(hub: Hub) {
        self.hub = hub
    }

    var windowControllers: [IslandWindowController] { Array(controllers.values) }

    /// Converges the windows to the current screens and preferences. Safe to call repeatedly.
    func rebuild() {
        let screens = Self.targetScreens(for: Prefs.get(Prefs.screens))
        let wanted = Set(screens.map(\.displayID))
        for (id, controller) in controllers where !wanted.contains(id) {
            controller.close()
            controllers[id] = nil
        }
        for screen in screens {
            if let controller = controllers[screen.displayID] {
                controller.place(on: screen)
            } else {
                controllers[screen.displayID] = IslandWindowController(screen: screen, hub: hub)
            }
        }
    }

    static func targetScreens(for choice: ScreenChoice) -> [NSScreen] {
        switch choice {
        case .builtIn:
            if let builtIn = NSScreen.screens.first(where: \.isBuiltIn) { return [builtIn] }
            return Array(NSScreen.screens.prefix(1))
        case .main:
            return Array(NSScreen.screens.prefix(1))
        case .all:
            return NSScreen.screens
        }
    }
}
