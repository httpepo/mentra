import AppKit
import SwiftUI

struct CalendarSettingsPane: View {
    let service: CalendarService
    @AppStorage(Prefs.calendarPageEnabled) private var pageEnabled: Bool
    @AppStorage(Prefs.calendarShowsInNotch) private var showsInNotch: Bool

    var body: some View {
        Form {
            Section {
                Toggle("Show Calendar Page", isOn: $pageEnabled)
                Toggle("Show Events in the Closed Notch", isOn: $showsInNotch)
                    .disabled(!pageEnabled)
            } footer: {
                Text("A countdown starts 10 minutes before an event. While the event runs, a ring shows how much of it is left.")
            }

            Section {
                CalendarAccessRow(title: "Calendar Access", kind: .events, access: service.eventAccess, service: service)
            }

            Section {
                Toggle("Show Reminders", isOn: Binding(get: { service.config.showsReminders },
                                                       set: { service.setShowsReminders($0) }))
                if service.config.showsReminders {
                    CalendarAccessRow(title: "Reminders Access", kind: .reminders, access: service.reminderAccess,
                                      service: service)
                }
            } footer: {
                Text("Reminders show up on the day they are due. Overdue ones show up today.")
            }

            ForEach(listed.byAccount, id: \.key) { account, calendars in
                Section(account) {
                    ForEach(calendars) { CalendarToggle(calendar: $0, service: service) }
                }
            }
        }
        .formStyle(.settings)
        .onAppear { service.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            service.refresh()
        }
    }

    private var listed: [CalendarInfo] {
        service.calendars.filter { $0.kind == .events || service.config.showsReminders }
    }
}

private struct CalendarAccessRow: View {
    let title: String
    let kind: CalendarInfo.Kind
    let access: CalendarAccess
    let service: CalendarService

    var body: some View {
        LabeledContent(title) {
            switch access {
            case .allowed:
                Text("Allowed").foregroundStyle(SettingsPalette.note)
            case .notAsked:
                Button("Allow \(title)…") { service.requestAccess(to: kind) }
            case .denied:
                HStack {
                    Text("Denied").foregroundStyle(SettingsPalette.note)
                    Button("Open System Settings…") { kind.openPrivacySettings() }
                }
            }
        }
    }
}

private struct CalendarToggle: View {
    let calendar: CalendarInfo
    let service: CalendarService

    var body: some View {
        Toggle(isOn: Binding(get: { !service.config.hidden.contains(calendar.id) },
                             set: { service.setShown($0, calendar: calendar.id) })) {
            HStack(spacing: 8) {
                Circle().fill(calendar.color.color).frame(width: 10, height: 10)
                Text(calendar.title)
                if calendar.kind == .reminders { Text("Reminders").foregroundStyle(SettingsPalette.note) }
            }
        }
    }
}
