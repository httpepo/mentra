import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, music, equalizer, overlays, lockScreen, faceUnlock, calendar, weather, shelf, agents, about
    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .music: "Music"
        case .equalizer: "Equalizer"
        case .overlays: "Overlays"
        case .lockScreen: "Lock Screen"
        case .faceUnlock: "Face Unlock"
        case .calendar: "Calendar"
        case .weather: "Weather"
        case .shelf: "Shelf"
        case .agents: "Agents"
        case .about: "About"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .music: "music.note"
        case .equalizer: "slider.vertical.3"
        case .overlays: "rectangle.stack"
        case .lockScreen: "lock.display"
        case .faceUnlock: "faceid"
        case .calendar: "calendar"
        case .weather: "cloud.sun"
        case .shelf: "tray.full"
        case .agents: "sparkles"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
    let hub: Hub
    @Bindable var navigation: SettingsNavigation

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $navigation.pane) { pane in
                Label(pane.title, systemImage: pane.symbolName).tag(pane)
                    .badge(pane == .about && hub.updates.state.release != nil ? 1 : 0)
            }
            .navigationSplitViewColumnWidth(180)
        } detail: {
            Group {
                switch navigation.pane ?? .general {
                case .general: GeneralSettingsPane()
                case .music: MusicSettingsPane(service: hub.nowPlaying, lastFM: hub.lastFM)
                case .equalizer: EqualizerSettingsPane(service: hub.equalizer)
                case .overlays: OverlaysSettingsPane()
                case .lockScreen: LockScreenSettingsPane(service: hub.lockScreen)
                case .faceUnlock: FaceUnlockSettingsPane(service: hub.faceUnlock)
                case .calendar: CalendarSettingsPane(service: hub.calendar)
                case .weather: WeatherSettingsPane(service: hub.weather)
                case .shelf: ShelfSettingsPane(service: hub.shelf)
                case .agents: AgentSettingsPane(service: hub.agent)
                case .about: AboutPane(service: hub.updates)
                }
            }
            .navigationTitle((navigation.pane ?? .general).title)
        }
        .frame(width: 720, height: 540)
    }
}
