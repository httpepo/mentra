import AppKit
import Observation
import SwiftUI

/// Which settings pane is showing. Held outside the view so callers can open a specific pane.
@MainActor
@Observable
final class SettingsNavigation {
    var pane: SettingsPane? = .general
}

/// Mentra's settings window. A plain window rather than a SwiftUI `Settings` scene, so the island's
/// context menu, the menu bar and a relaunch can all open it.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    var hub: Hub?
    private let navigation = SettingsNavigation()
    private var window: NSWindow?

    /// Shows the window, switching to `pane` when given.
    func show(pane: SettingsPane? = nil) {
        guard let hub else { return }
        hub.updates.check()
        if let pane { navigation.pane = pane }
        if window == nil {
            let root = SettingsView(hub: hub, navigation: navigation)
            let window = NSWindow(contentViewController: NSHostingController(rootView: root))
            window.title = "Mentra"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        #if DEBUG
        if HiddenCopy.isOn, let window {
            HiddenCopy.hide(window, layersBelowDesktop: 3)
            return window.orderFrontRegardless()
        }
        #endif
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

#if DEBUG
extension SettingsWindowController {
    var visibleWindow: NSWindow? { window.flatMap { $0.isVisible ? $0 : nil } }
}
#endif
