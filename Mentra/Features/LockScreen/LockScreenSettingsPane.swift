import SwiftUI

struct LockScreenSettingsPane: View {
    let service: LockScreenService
    @AppStorage(Prefs.lockScreenShowCard) private var showCard: Bool
    @AppStorage(Prefs.lockScreenDisplay) private var display: LockScreenDisplay
    @AppStorage(Prefs.lockScreenOffset) private var offset: Double
    @AppStorage(Prefs.lockScreenShowLyrics) private var showLyrics: Bool
    @AppStorage(Prefs.lockScreenKeepAwake) private var keepAwake: Bool
    @AppStorage(Prefs.lockScreenKeepAwakeMinutes) private var keepAwakeMinutes: Int

    var body: some View {
        Form {
            Section {
                Toggle("Show on Lock Screen", isOn: $showCard)
            } footer: {
                Text("The card never takes keyboard focus, so typing your password is unaffected.")
            }

            Section {
                Picker("Display", selection: $display) {
                    ForEach(LockScreenDisplay.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Vertical Position") {
                    Slider(value: $offset, in: CardGeometry.offsetRange, step: 10)
                    Text(offset, format: .number.sign(strategy: .always(includingZero: false)))
                        .monospacedDigit()
                        .foregroundStyle(SettingsPalette.note)
                        .frame(width: 36, alignment: .trailing)
                }
                Toggle("Show Lyrics", isOn: $showLyrics)
            } header: {
                Text("Card")
            } footer: {
                Text("Built-in Display falls back to the main display when the lid is closed. To find lyrics, Mentra sends the song's title, artist, album and length to lrclib.net.")
            }
            .disabled(!showCard)

            Section {
                Toggle("Keep Display On While Music Plays", isOn: $keepAwake)
                Picker("Duration", selection: $keepAwakeMinutes) {
                    Text("15 Minutes").tag(15)
                    Text("30 Minutes").tag(30)
                    Text("1 Hour").tag(60)
                }
                .disabled(!keepAwake)
            } footer: {
                Text("Counts from when the Mac locks. A pause longer than \(Int(KeepAwakeRule.grace)) seconds lets the display sleep.")
            }
            .disabled(!showCard)
        }
        .formStyle(.settings)
    }
}
