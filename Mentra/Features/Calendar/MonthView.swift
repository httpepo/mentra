import SwiftUI

struct MonthView: View {
    let agenda: Agenda?
    let now: Date
    let canAddEvents: Bool
    @Binding var state: CalendarPageState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                ZStack(alignment: .leading) {
                    title
                        .id(state.grid.month)
                        .transition(.blurReplace)
                }
                Spacer(minLength: 0)
                CircleButton(symbol: "chevron.left", title: "Previous Month") { state.turnMonth(by: -1) }
                CircleButton(symbol: "chevron.right", title: "Next Month") { state.turnMonth(by: 1) }
                if canAddEvents {
                    CircleButton(symbol: "plus", title: "New Event") { state.startNewEvent() }
                }
            }
            .frame(height: 18)
            .padding(.leading, 9)
            .padding(.bottom, 5)
            weekdays
                .frame(height: 11)
                .padding(.bottom, 1)
            ZStack {
                days
                    .id(state.grid.month)
                    .transition(.blurReplace)
            }
        }
        .animation(.smooth(duration: 0.25), value: state.grid.month)
    }

    private var title: some View {
        Button { state.select(.now) } label: {
            HStack(spacing: 5) {
                Text(state.grid.month, format: .dateTime.month(.wide))
                    .font(.system(size: 13, weight: .semibold))
                Text(state.grid.month, format: .dateTime.year())
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Go to Today")
    }

    private var weekdays: some View {
        let calendar = Calendar.autoupdatingCurrent
        return HStack(spacing: 0) {
            ForEach(state.grid.days.prefix(7), id: \.self) { day in
                Text(calendar.veryShortStandaloneWeekdaySymbols[calendar.component(.weekday, from: day) - 1])
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(calendar.isDateInWeekend(day) ? 0.3 : 0.45))
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private var days: some View {
        let calendar = Calendar.autoupdatingCurrent
        return VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { week in
                HStack(spacing: 0) {
                    ForEach(state.grid.days[week * 7..<week * 7 + 7], id: \.self) { day in
                        DayCell(day: day, isToday: calendar.isDate(day, inSameDayAs: now), isSelected: day == state.day,
                                isInMonth: calendar.isDate(day, equalTo: state.grid.month, toGranularity: .month),
                                isWeekend: calendar.isDateInWeekend(day), agenda: agenda) { state.select(day) }
                    }
                }
            }
        }
    }
}

private struct DayCell: View {
    let day: Date
    let isToday: Bool
    let isSelected: Bool
    let isInMonth: Bool
    let isWeekend: Bool
    let agenda: Agenda?
    let select: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: select) {
            Text(day, format: .dateTime.day())
                .font(.system(size: 10.5, weight: isToday || isSelected ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { Circle().fill(disc).frame(width: 18, height: 18) }
                .overlay { if isInMonth, !isToday, !isSelected { dots } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var ink: Color {
        if isToday { return .white }
        if isSelected { return .black }
        return .white.opacity(!isInMonth ? 0.2 : isWeekend ? 0.5 : 0.88)
    }

    private var disc: Color {
        if isToday { return .red }
        return .white.opacity(isSelected ? 1 : isHovering ? 0.12 : 0)
    }

    private var dots: some View {
        HStack(spacing: 1) {
            ForEach(agenda?.colors(on: day) ?? [], id: \.self) { color in
                Circle().fill(color.onBlack).frame(width: 3, height: 3)
            }
        }
        .offset(y: 6.5)
    }

    private var label: Text {
        let date = day.formatted(date: .complete, time: .omitted)
        guard let agenda else { return Text(date) }
        return Text("\(date), ^[\(agenda[day].count) item](inflect: true)")
    }
}
