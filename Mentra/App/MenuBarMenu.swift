import SwiftUI

struct MenuBarMenu: View {
    let hub: Hub

    var body: some View {
        if let release = hub.updates.state.release {
            Button("Update to Mentra \(release.version.description)…") {
                SettingsWindowController.shared.show(pane: .about)
            }
        }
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
