import SwiftUI

struct OverlaysSettingsPane: View {
    var body: some View {
        Form {
            HUDSettingsSection()
            Section {
                ForEach(Overlay.Kind.allCases) { OverlayKindRow(kind: $0) }
            } header: {
                Text("Show in the Notch")
            } footer: {
                Text("Overlays not ticked for Focus stay hidden while a Focus mode is on.")
            }
            SystemSettingsSection()
        }
        .formStyle(.settings)
    }
}

private struct OverlayKindRow: View {
    let kind: Overlay.Kind
    @AppStorage private var enabled: Bool
    @AppStorage private var duringFocus: Bool

    init(kind: Overlay.Kind) {
        self.kind = kind
        _enabled = AppStorage(Prefs.overlayEnabled(kind))
        _duringFocus = AppStorage(Prefs.overlayDuringFocus(kind))
    }

    var body: some View {
        HStack {
            Label(kind.title, systemImage: kind.symbolName)
            Spacer()
            if kind != .focus {
                Toggle("During Focus", isOn: $duringFocus)
                    .toggleStyle(.checkbox)
                    .disabled(!enabled)
                    .foregroundStyle(SettingsPalette.note)
            }
            Toggle(kind.title, isOn: $enabled)
                .labelsHidden()
        }
    }
}
