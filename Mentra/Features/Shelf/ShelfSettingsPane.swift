import SwiftUI

struct ShelfSettingsPane: View {
    let service: ShelfService
    @AppStorage(Prefs.shelfAcceptsDrops) private var acceptsDrops: Bool

    var body: some View {
        Form {
            Section {
                Toggle("Accept Files Dragged to the Notch", isOn: $acceptsDrops)
            } footer: {
                Text("Files dragged to the notch open two drop zones. Shelf, on the left, keeps them on the island's Shelf page. AirDrop, on the right, sends them to a nearby device.")
            }

            Section {
                LabeledContent("Files on the Shelf") {
                    Text(service.items.count, format: .number).foregroundStyle(SettingsPalette.note)
                }
                Button("Clear Shelf") { service.removeAll() }
                    .disabled(!service.hasItems)
            } footer: {
                Text("The shelf empties when Mentra quits. Clearing it leaves the files where they are.")
            }
        }
        .formStyle(.settings)
    }
}
