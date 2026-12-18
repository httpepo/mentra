import SwiftUI

struct MenuBarMenu: View {
    let hub: Hub

    var body: some View {
        Button("Settings…") { SettingsWindowController.shared.show() }
            .keyboardShortcut(",")
        #if DEBUG
        Menu("Preview Overlay") {
            ForEach(Overlay.samples, id: \.kind) { overlay in
                Button(overlay.kind.title) { hub.overlays.post(overlay, force: true) }
            }
        }
        #endif
        Divider()
        Button("Quit Mentra") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
