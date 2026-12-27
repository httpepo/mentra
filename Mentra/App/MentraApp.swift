import SwiftUI

@main
struct MentraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(Prefs.showMenuBarIcon) private var showMenuBarIcon: Bool

    var body: some Scene {
        MenuBarExtra("Mentra", image: .menuBarIcon, isInserted: menuBarIconBinding) {
            MenuBarMenu(hub: appDelegate.hub)
        }
    }

    private var menuBarIconBinding: Binding<Bool> {
        Binding(get: { showMenuBarIcon }, set: { if $0 != showMenuBarIcon { showMenuBarIcon = $0 } })
    }
}
