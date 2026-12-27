import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class SettingsNavigation {
    var pane: SettingsPane? = .general
}

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    var hub: Hub?
    private let navigation = SettingsNavigation()
    private var window: NSWindow?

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
