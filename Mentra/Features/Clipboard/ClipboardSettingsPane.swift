import SwiftUI

struct ClipboardSettingsPane: View {
    let service: ClipboardService
    @AppStorage(Prefs.clipboardEnabled) private var isEnabled: Bool
    @AppStorage(Prefs.clipboardLimit) private var limit: Int
    @State private var confirmingDeletion = false

    var body: some View {
        Form {
            Section {
                Toggle("Keep What You Copy", isOn: $isEnabled)
                if isEnabled {
                    PermissionRow(.clipboard)
                }
            } footer: {
                Text("Text, links, images and files that you copy show up on the Clipboard page of the island. Mentra skips what password apps and private browser windows copy.")
            }

            Section {
                Picker("Copies to Keep", selection: $limit) {
                    ForEach([25, 50, 100, 200], id: \.self) { Text($0, format: .number) }
                }
                LabeledContent("Copies Kept") {
                    Text(service.history.clips.count, format: .number).foregroundStyle(SettingsPalette.note)
                }
                if service.isLocked {
                    Text("Mentra can't open the copies it saved. New copies last only until Mentra quits. Deleting all copies starts over.")
                        .foregroundStyle(SettingsPalette.note)
                }
                Button("Delete All Copies…") { confirmingDeletion = true }
                    .disabled(service.history.clips.isEmpty && !service.isLocked)
            } header: {
                Text("History")
            } footer: {
                Text("Pinned copies stay until you remove them. Everything is encrypted on this Mac and never leaves it.")
            }

            Section {
                PermissionRow(.macControl)
            } header: {
                Text("Paste with a Click")
            } footer: {
                Text("A click pastes the copy where you are typing. Without this access, it only puts the copy back on the clipboard.")
            }
        }
        .formStyle(.settings)
        .confirmationDialog("Delete all copies?", isPresented: $confirmingDeletion) {
            Button("Delete", role: .destructive) { service.deleteAll() }
        } message: {
            Text("Deletes every copy that Mentra keeps, the pinned ones included. What is on the clipboard stays there.")
        }
    }
}
