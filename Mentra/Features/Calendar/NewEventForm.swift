import SwiftUI

struct NewEventForm: View {
    let service: CalendarService
    @Binding var text: String
    let day: Date
    let now: Date
    let finish: (Date?) -> Void
    @AppStorage(Prefs.calendarForNewEvents) private var preferredCalendar: String
    @State private var isAdding = false
    @State private var failure: String?

    var body: some View {
        let draft = draft
        let calendars = service.calendarsForNewEvents
        let calendar = calendars.first { $0.id == preferredCalendar }
            ?? calendars.first(where: \.isDefault) ?? calendars.first
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                CircleButton(symbol: "chevron.left", title: "Back to Month") { finish(nil) }
                Text("New Event")
                    .font(.system(size: 13, weight: .semibold))
            }
            .frame(height: 18)
            .padding(.bottom, 8)
            EventTextField(text: $text, prompt: "Lunch tomorrow at 1pm") { add(to: calendar) }
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(.white.opacity(0.1), in: .rect(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 5) {
                if let failure {
                    FormLine(symbol: "exclamationmark.triangle.fill", text: failure, color: .red, lines: 2)
                } else {
                    FormLine(symbol: "calendar", text: draft.title, color: .white.opacity(isEmpty ? 0.35 : 0.95))
                    FormLine(symbol: "clock", text: draft.summary, color: .white.opacity(0.75))
                }
            }
            .padding(.top, 9)
            if let calendar {
                CalendarMenu(calendars: calendars, chosen: calendar) { preferredCalendar = $0.id }
                    .padding(.top, 5)
            }
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                Button { add(to: calendar) } label: { Text("Add").padding(.horizontal, 5) }
                    .buttonStyle(CapsuleButtonStyle(fill: .white, ink: .black))
                    .disabled(isEmpty || isAdding)
                Button("Cancel") { finish(nil) }
                    .buttonStyle(CapsuleButtonStyle())
            }
        }
        .padding(.leading, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .onTapGesture {}
        .onChange(of: text) { failure = nil }
    }

    private var draft: EventDraft { EventDraft(typed: text, on: day, now: now, calendar: .autoupdatingCurrent) }
    private var isEmpty: Bool { text.allSatisfy(\.isWhitespace) }

    private func add(to calendar: CalendarInfo?) {
        guard !isEmpty, !isAdding else { return }
        let draft = draft
        isAdding = true
        failure = nil
        Task {
            defer { isAdding = false }
            do {
                finish(try await service.add(draft, to: calendar?.id).start)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

private struct FormLine: View {
    let symbol: String
    let text: String
    let color: Color
    var lines = 1

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .opacity(0.6)
                .frame(width: 12)
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(lines)
                .minimumScaleFactor(0.8)
                .help(text)
        }
        .foregroundStyle(color)
    }
}

private struct CalendarMenu: View {
    let calendars: [CalendarInfo]
    let chosen: CalendarInfo
    let choose: (CalendarInfo) -> Void

    var body: some View {
        Menu {
            ForEach(calendars.byAccount, id: \.key) { account, calendars in
                Section(account) {
                    ForEach(calendars) { calendar in
                        Toggle(calendar.title, isOn: Binding(get: { calendar == chosen }, set: { _ in choose(calendar) }))
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Circle().fill(chosen.color.onBlack).frame(width: 8, height: 8).frame(width: 12)
                Text(chosen.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.4))
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("Calendar")
        .accessibilityLabel("Calendar")
        .accessibilityValue(chosen.title)
    }
}

extension CalendarService {
    var calendarsForNewEvents: [CalendarInfo] {
        calendars.filter { $0.kind == .events && $0.isWritable && !config.hidden.contains($0.id) }
    }
}

extension [CalendarInfo] {
    var byAccount: [(key: String, value: [CalendarInfo])] {
        Dictionary(grouping: self, by: \.account).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
    }
}

private extension EventDraft {
    var summary: String {
        guard isAllDay else { return "\(start.dayName) · \(start.clockTimes(to: end))" }
        return end > start ? "\(start.dayName) – \(end.dayName) · All day" : "\(start.dayName) · All day"
    }
}

private extension Date {
    var dayName: String {
        let style = FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        let isThisYear = Calendar.autoupdatingCurrent.isDate(self, equalTo: .now, toGranularity: .year)
        return formatted(isThisYear ? style : style.year())
    }
}
