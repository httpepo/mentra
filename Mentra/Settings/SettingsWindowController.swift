import AppKit
import SwiftUI

/// Mentra's settings window. A plain window rather than a SwiftUI `Settings` scene, so the island's
/// context menu, the menu bar and a relaunch can all open it.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    var hub: Hub?
    private var window: NSWindow?

    func show() {
        guard let hub else { return }
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(hub: hub)))
            window.title = "Mentra"
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
