import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, music, overlays, weather, agents, about
    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .music: "Music"
        case .overlays: "Overlays"
        case .weather: "Weather"
        case .agents: "Agents"
        case .about: "About"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .music: "music.note"
        case .overlays: "rectangle.stack"
        case .weather: "cloud.sun"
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
            }
            .navigationSplitViewColumnWidth(180)
        } detail: {
            Group {
                switch navigation.pane ?? .general {
                case .general: GeneralSettingsPane(hub: hub)
                case .music: MusicSettingsPane(service: hub.nowPlaying)
                case .overlays: OverlaysSettingsPane()
                case .weather: WeatherSettingsPane(service: hub.weather)
                case .agents: AgentSettingsPane(service: hub.agent)
                case .about: AboutPane()
                }
            }
            .navigationTitle((navigation.pane ?? .general).title)
        }
        .frame(width: 720, height: 540)
    }
}
