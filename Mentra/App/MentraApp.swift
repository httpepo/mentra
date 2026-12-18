import SwiftUI

@main
struct MentraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(Prefs.showMenuBarIcon) private var showMenuBarIcon: Bool

    var body: some Scene {
        MenuBarExtra("Mentra", systemImage: "capsule.inset.filled", isInserted: menuBarIconBinding) {
            MenuBarMenu(hub: appDelegate.hub)
        }
    }

    /// SwiftUI re-sets `isInserted` on every scene update. Writing only real changes keeps those
    /// no-op sets from touching UserDefaults, which would invalidate this scene and loop forever.
    private var menuBarIconBinding: Binding<Bool> {
        Binding(get: { showMenuBarIcon }, set: { if $0 != showMenuBarIcon { showMenuBarIcon = $0 } })
    }
}
