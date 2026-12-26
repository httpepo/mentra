import SwiftUI

struct AgendaList: View {
    private static let denseRow: CGFloat = 23

    let service: CalendarService
    let items: [AgendaItem]?
    let day: Date
    let now: Date
    @Binding var side: CalendarPageState.Side

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            heading
            if let items, !items.isEmpty {
                ViewThatFits(in: .vertical) {
                    rows(items, dense: false)
                    rows(items, dense: true)
                    scrollingRows(items)
                }
            } else if items != nil {
                Text("Nothing Planned")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var heading: some View {
        let calendar = Calendar.autoupdatingCurrent
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        let name: String? = calendar.isDate(day, inSameDayAs: now) ? "Today" : day == tomorrow ? "Tomorrow" : nil
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(name ?? day.formatted(.dateTime.weekday(.wide)))
                .font(.system(size: 13, weight: .semibold))
            Text(day, format: name == nil ? .dateTime.month(.wide).day() : .dateTime.weekday(.wide).month(.wide).day())
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
        }
        .lineLimit(1)
        .frame(height: 18)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func rows(_ items: [AgendaItem], dense: Bool) -> some View {
        VStack(spacing: dense ? 2 : 3) {
            ForEach(items) { item in
                switch item {
                case .event(let event):
                    EventRow(event: event, day: day, now: now, denseHeight: dense ? Self.denseRow : nil,
                             isShown: side == .event(event.id)) {
                        side = side == .event(event.id) ? .month : .event(event.id)
                    }
                case .reminder(let reminder):
                    ReminderRow(reminder: reminder, now: now, height: dense ? Self.denseRow : 26) {
                        service.setCompleted(!reminder.isCompleted, reminder: reminder.id)
                    }
                }
            }
        }
    }

    private func scrollingRows(_ items: [AgendaItem]) -> some View {
        let gap: CGFloat = 5, peek: CGFloat = 10
        return ScrollViewReader { proxy in
            ScrollView(.vertical) { rows(items, dense: true).scrollTargetLayout() }
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.never)
                .contentMargins(.top, gap, for: .scrollContent)
                .contentMargins(.bottom, peek, for: .scrollContent)
                .onAppear {
                    if let current = currentItem(in: items) { proxy.scrollTo(current, anchor: .top) }
                }
        }
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: gap)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: peek)
            }
        }
        .padding(.top, -gap)
        .id(day)
    }

    private func currentItem(in items: [AgendaItem]) -> AgendaItem.ID? {
        guard Calendar.autoupdatingCurrent.isDate(day, inSameDayAs: now) else { return nil }
        if let featured = FeaturedEvent(among: items.compactMap(\.event), at: now) { return .event(featured.event.id) }
        return items.first { item in
            switch item {
            case .event(let event): !event.isAllDay && event.start > now
            case .reminder(let reminder): reminder.hasTime && reminder.due > now
            }
        }?.id
    }
}

private struct EventRow: View {
    let event: CalendarEvent
    let day: Date
    let now: Date
    let denseHeight: CGFloat?
    let isShown: Bool
    let toggleDetails: () -> Void
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(tint).frame(width: 3)
            if denseHeight != nil || fillsDay {
                title
                if isRunning { time }
                Spacer(minLength: 0)
                if !isRunning { time }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    title
                    HStack(spacing: 4) {
                        time
                        if let place = event.meeting?.service ?? event.place {
                            Text("· \(place)")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            if let meeting = event.meeting, !event.isAllDay, event.start - FeaturedEvent.lead <= now, now < event.end {
                JoinButton(meeting: meeting)
                    .buttonStyle(isRunning ? CapsuleButtonStyle(fill: tint.opacity(0.9), ink: .black, isSmall: true)
                                           : CapsuleButtonStyle(isSmall: true))
            }
        }
        .lineLimit(1)
        .padding(.leading, 6)
        .padding(.trailing, 7)
        .padding(.vertical, denseHeight == nil ? 5 : 4)
        .frame(height: denseHeight ?? (fillsDay ? 26 : nil))
        .fixedSize(horizontal: false, vertical: true)
        .background(.white.opacity((isShown ? 0.16 : isRunning ? 0.11 : 0.055) + (isHovering ? 0.05 : 0)),
                    in: .rect(cornerRadius: 9, style: .continuous))
        .opacity(event.end <= now ? 0.45 : 1)
        .contentShape(.rect)
        .onTapGesture(perform: toggleDetails)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isShown ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, toggleDetails)
        .help(event.title)
    }

    private var title: some View {
        Text(event.title).font(.system(size: 12, weight: .semibold))
    }

    private var time: some View {
        Text(timeText)
            .font(.system(size: 10.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(isRunning ? tint : .white.opacity(fillsDay ? 0.45 : 0.55))
            .fixedSize()
    }

    private var timeText: String {
        if fillsDay { return "all day" }
        if isRunning, let countdown = event.countdown(at: now) { return countdown }
        if event.start < day { return "until \(event.end.formatted(date: .omitted, time: .shortened))" }
        if event.end >= nextDay { return "from \(event.start.formatted(date: .omitted, time: .shortened))" }
        return event.start.clockTimes(to: event.end)
    }

    private var tint: Color { event.calendar.color.onBlack }
    private var nextDay: Date { Calendar.autoupdatingCurrent.date(byAdding: .day, value: 1, to: day) ?? day }
    private var fillsDay: Bool { event.isAllDay || event.start <= day && event.end >= nextDay }
    private var isRunning: Bool { event.isRunning(at: now) && Calendar.autoupdatingCurrent.isDate(day, inSameDayAs: now) }
}

private struct ReminderRow: View {
    let reminder: CalendarReminder
    let now: Date
    let height: CGFloat
    let toggleCompleted: () -> Void

    var body: some View {
        let calendar = Calendar.autoupdatingCurrent
        let isOverdue = reminder.isOverdue(at: now, calendar: calendar)
        let isFromAnEarlierDay = isOverdue && !calendar.isDate(reminder.due, inSameDayAs: now)
        HStack(spacing: 2) {
            Button(action: toggleCompleted) {
                Image(systemName: reminder.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(reminder.list.color.onBlack)
                    .frame(width: 25, height: height)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(reminder.isCompleted ? "Mark as Not Completed" : "Mark as Completed")
            Text(reminder.title)
                .font(.system(size: 12, weight: .semibold))
                .strikethrough(reminder.isCompleted)
            Spacer(minLength: 6)
            if reminder.hasTime || isFromAnEarlierDay {
                Text(reminder.due, format: isFromAnEarlierDay ? .dateTime.month(.abbreviated).day()
                                                              : .dateTime.hour().minute())
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(isOverdue ? .red : .white.opacity(0.55))
                    .fixedSize()
            }
        }
        .lineLimit(1)
        .padding(.trailing, 7)
        .frame(height: height)
        .background(.white.opacity(0.055), in: .rect(cornerRadius: 9, style: .continuous))
        .opacity(reminder.isCompleted ? 0.45 : 1)
        .contentShape(.rect)
        .onTapGesture {}
        .accessibilityElement(children: .combine)
        .help(reminder.title)
    }
}

extension AgendaItem {
    var event: CalendarEvent? {
        if case .event(let event) = self { event } else { nil }
    }
}
