import AppKit
import SwiftUI

struct CalendarPage: View {
    let service: CalendarService
    @Binding var state: CalendarPageState
    let endNewEvent: (Date?) -> Void

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            HStack(alignment: .top, spacing: 14) {
                dayColumn(now: timeline.date)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .accessibilityElement(children: .contain)
                sideColumn(now: timeline.date)
                    .frame(width: 206)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .accessibilityElement(children: .contain)
            }
        }
        .foregroundStyle(.white)
        .onChange(of: [state.grid, dayGrid], initial: true) { _, grids in service.show(grids) }
    }

    private var dayGrid: MonthGrid { MonthGrid(containing: state.day, calendar: .autoupdatingCurrent) }

    private var items: [AgendaItem]? { service.agenda(for: dayGrid)?[state.day] }

    private var shownEvent: CalendarEvent? {
        guard case .event(let id) = state.side else { return nil }
        return items?.lazy.compactMap(\.event).first { $0.id == id }
    }

    @ViewBuilder private func dayColumn(now: Date) -> some View {
        switch service.eventAccess {
        case .allowed:
            AgendaList(service: service, items: items, day: state.day, now: now, side: $state.side)
        case .notAsked:
            AccessNotice(symbol: "calendar", title: "See Your Day Here",
                         detail: "Mentra shows the events of the Calendar app and sends them nowhere.",
                         action: "Allow Calendar Access…") { service.requestAccess(to: .events) }
        case .denied:
            AccessNotice(symbol: "calendar.badge.exclamationmark", title: "Calendar Access Is Off",
                         detail: "Turn on full access for Mentra in System Settings.",
                         action: "Open System Settings…") { CalendarInfo.Kind.events.openPrivacySettings() }
        }
    }

    private func sideColumn(now: Date) -> some View {
        ZStack(alignment: .top) {
            if let event = shownEvent {
                EventDetails(event: event, now: now) { state.side = .month }
                    .id(event.id)
                    .transition(.blurReplace)
            } else if state.side == .newEvent {
                NewEventForm(service: service, text: $state.draft, day: state.day, now: now, finish: endNewEvent)
                    .transition(.blurReplace)
            } else {
                MonthView(agenda: service.agenda(for: state.grid), now: now,
                          canAddEvents: !service.calendarsForNewEvents.isEmpty, state: $state)
                    .transition(.blurReplace)
            }
        }
        .animation(.smooth(duration: 0.25), value: state.side)
    }
}

private struct AccessNotice: View {
    let symbol: String
    let title: String
    let detail: String
    let action: String
    let perform: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 240)
            Button(action, action: perform)
                .buttonStyle(CapsuleButtonStyle())
                .padding(.top, 3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct CapsuleButtonStyle: ButtonStyle {
    var fill = Color.white.opacity(0.14)
    var ink = Color.white.opacity(0.9)
    var isSmall = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            .font(.system(size: isSmall ? 10.5 : 11, weight: .semibold))
            .foregroundStyle(ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, isSmall ? 8 : 11)
            .padding(.vertical, isSmall ? 3 : 5)
            .background(fill, in: .capsule)
            .contentShape(.capsule)
            .opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.6 : 1)
    }
}

struct CircleButton: View {
    let symbol: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 18, height: 18)
                .background(.white.opacity(0.12), in: .circle)
                .contentShape(Rectangle().inset(by: -2.5))
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

extension CalendarInfo.Kind {
    func openPrivacySettings() {
        let pane = self == .events ? "Privacy_Calendars" : "Privacy_Reminders"
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

extension CalendarColor {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    var onBlack: Color {
        let readable = 0.55, luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        guard luminance < readable else { return color }
        let gain = min(readable / max(luminance, 0.01), 1 / max(red, green, blue, 0.01))
        let lift = (readable - luminance * gain) / (1 - luminance * gain)
        func lightened(_ part: Double) -> Double { part * gain * (1 - lift) + lift }
        return Color(.sRGB, red: lightened(red), green: lightened(green), blue: lightened(blue))
    }
}
