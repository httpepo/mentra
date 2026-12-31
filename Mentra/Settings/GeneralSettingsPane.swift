import ServiceManagement
import SwiftUI

struct GeneralSettingsPane: View {
    @AppStorage(Prefs.expandOnHover) private var expandOnHover: Bool
    @AppStorage(Prefs.haptics) private var haptics: Bool
    @AppStorage(Prefs.hideInFullscreen) private var hideInFullscreen: Bool
    @AppStorage(Prefs.hideFromScreenCapture) private var hideFromScreenCapture: Bool
    @AppStorage(Prefs.screens) private var screens: ScreenChoice
    @AppStorage(Prefs.notchWidthAdjust) private var widthAdjust: Double
    @AppStorage(Prefs.notchHeightAdjust) private var heightAdjust: Double
    @AppStorage(Prefs.showNotchOutline) private var showNotchOutline: Bool
    @AppStorage(Prefs.showMenuBarIcon) private var showMenuBarIcon: Bool
    @AppStorage(Prefs.keepDisplayAwake) private var keepDisplayAwake: Bool
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var confirmingReset = false

    var body: some View {
        Form {
            Section("Behavior") {
                Toggle("Expand on Hover", isOn: $expandOnHover)
                Toggle("Haptic Feedback", isOn: $haptics)
                Toggle("Hide in Full Screen", isOn: $hideInFullscreen)
                Toggle("Hide from Screen Capture", isOn: $hideFromScreenCapture)
            }

            Section("Display") {
                Picker("Show On", selection: $screens) {
                    ForEach(ScreenChoice.allCases) { Text($0.title).tag($0) }
                }
            }

            Section {
                Toggle("Red Outline", isOn: $showNotchOutline)
                LabeledContent("Width") {
                    Slider(value: $widthAdjust, in: -30...30, step: 1)
                    Text(widthAdjust, format: .number.sign(strategy: .always(includingZero: false)))
                        .monospacedDigit().foregroundStyle(SettingsPalette.note).frame(width: 32, alignment: .trailing)
                }
                LabeledContent("Height") {
                    Slider(value: $heightAdjust, in: -10...10, step: 1)
                    Text(heightAdjust, format: .number.sign(strategy: .always(includingZero: false)))
                        .monospacedDigit().foregroundStyle(SettingsPalette.note).frame(width: 32, alignment: .trailing)
                }
                Button("Reset Size") {
                    widthAdjust = 0
                    heightAdjust = 0
                }
            } header: {
                Text("Notch Size")
            } footer: {
                Text("Turn on the red outline, then nudge the island until the outline matches your notch exactly.")
            }

            Section("App") {
                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
                Toggle("Menu Bar Icon", isOn: $showMenuBarIcon)
                Toggle("Keep Display Awake", isOn: $keepDisplayAwake)
                Button("Reset All Settings…", role: .destructive) { confirmingReset = true }
            }
        }
        .formStyle(.settings)
        .confirmationDialog("Reset all settings?", isPresented: $confirmingReset) {
            Button("Reset", role: .destructive) { Prefs.resetAll() }
        } message: {
            Text("Returns every preference to its default. Launch at Login is not affected.")
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
