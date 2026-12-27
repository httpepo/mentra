import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let hub = Hub()
    private var islands: IslandManager?
    private let keepAwake = KeepAwake()
    private var observers: [NSObjectProtocol] = []
    private var windowConfig = WindowConfig.current
    #if DEBUG
    private var debugCommands: DebugCommands?
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        SettingsWindowController.shared.hub = hub
        hub.start()
        let islands = IslandManager(hub: hub)
        islands.rebuild()
        self.islands = islands
        keepAwake.set(Prefs.get(Prefs.keepDisplayAwake))
        #if DEBUG
        debugCommands = DebugCommands(hub: hub) { [weak self] in self?.islands?.windowControllers ?? [] }
        #endif

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.islands?.rebuild() }
        })
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.preferencesChanged() }
        })

        if !Prefs.get(Prefs.hasLaunchedBefore) {
            Prefs.set(Prefs.hasLaunchedBefore, true)
            SettingsWindowController.shared.show()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return false
    }

    private func preferencesChanged() {
        keepAwake.set(Prefs.get(Prefs.keepDisplayAwake))
        let config = WindowConfig.current
        guard config != windowConfig else { return }
        windowConfig = config
        islands?.rebuild()
    }
}

private struct WindowConfig: Equatable {
    var screens: ScreenChoice
    var widthAdjust: Double
    var heightAdjust: Double
    var hideFromScreenCapture: Bool
    var hideInFullscreen: Bool
    var playerShortcuts: Bool

    @MainActor static var current: WindowConfig {
        WindowConfig(screens: Prefs.get(Prefs.screens),
                     widthAdjust: Prefs.get(Prefs.notchWidthAdjust),
                     heightAdjust: Prefs.get(Prefs.notchHeightAdjust),
                     hideFromScreenCapture: Prefs.get(Prefs.hideFromScreenCapture),
                     hideInFullscreen: Prefs.get(Prefs.hideInFullscreen),
                     playerShortcuts: Prefs.get(Prefs.playerShortcutsEnabled))
    }
}

extension Prefs {
    static let hasLaunchedBefore = PrefKey("app.hasLaunchedBefore", false)
}
