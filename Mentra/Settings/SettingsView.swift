import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, music, equalizer, overlays, lockScreen, faceUnlock, calendar, weather, shelf, clipboard, agents, about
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
        case .clipboard: "Clipboard"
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
        case .clipboard: "doc.on.clipboard"
        case .agents: "sparkles"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
    static let size = CGSize(width: 720, height: 540)

    let hub: Hub
    @Bindable var navigation: SettingsNavigation
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $navigation.pane) { pane in
                let isChosen = pane == navigation.pane
                PaneLabel(pane: pane, isChosen: isChosen).tag(pane)
                    .badge(pane == .about && hub.updates.state.release != nil ? updateBadge(isChosen: isChosen) : nil)
                    .background { SystemHighlightRemover() }
                    .listRowBackground(isChosen ? ChosenPaneBackground() : nil)
            }
            .scrollContentBackground(.hidden)
            .opacity(appearsActive ? 1 : 0.5)
            .background(alignment: .bottom) {
                if navigation.pane == .about {
                    SettingsCoverGlow(alignment: .leading)
                } else {
                    SettingsGlow().frame(height: 160)
                }
            }
            .background(SettingsPalette.sidebar)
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
                case .clipboard: ClipboardSettingsPane(service: hub.clipboard)
                case .agents: AgentSettingsPane(service: hub.agent)
                case .about: AboutPane(service: hub.updates)
                }
            }
            .background(SettingsPalette.window)
            .navigationTitle((navigation.pane ?? .general).title)
        }
        .foregroundStyle(SettingsPalette.text, SettingsPalette.note, SettingsPalette.track)
        .buttonStyle(SettingsButtonStyle())
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private func updateBadge(isChosen: Bool) -> Text {
        Text("1").foregroundStyle(isChosen ? SettingsPalette.onChosen : SettingsPalette.note)
    }
}

private struct PaneLabel: View {
    let pane: SettingsPane
    let isChosen: Bool

    var body: some View {
        Label {
            Text(pane.title)
                .fontWeight(isChosen ? .semibold : .regular)
                .foregroundStyle(isChosen ? SettingsPalette.onChosen : SettingsPalette.text)
        } icon: {
            Image(systemName: pane.symbolName)
                .foregroundStyle(isChosen ? SettingsPalette.onChosen : SettingsPalette.symbol)
        }
    }
}

private struct SystemHighlightRemover: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { RowView() }

    func updateNSView(_ view: NSView, context: Context) {}

    private final class RowView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let row = sequence(first: self as NSView, next: \.superview).lazy.compactMap { $0 as? NSTableRowView }.first
            row?.selectionHighlightStyle = .none
        }
    }
}

private struct ChosenPaneBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(SettingsPalette.chosen)
            .padding(.horizontal, 10)
    }
}
