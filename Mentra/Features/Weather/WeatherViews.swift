import SwiftUI

/// The island's weather page: the city and the weather now, then the next hours or, in the detailed
/// layout, the next five days.
struct WeatherPage: View {
    let service: WeatherService
    @AppStorage(Prefs.weatherUnits) private var units: UnitsPreference
    @AppStorage(Prefs.weatherDetailedLayout) private var isDetailed: Bool

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let unit = units.resolved(for: .autoupdatingCurrent)
            let windUnit = units.windUnit(for: .autoupdatingCurrent)
            if let snapshot = service.state.snapshot {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(snapshot.place.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                        RefreshStatus(service: service)
                    }
                    HStack(alignment: .top, spacing: 18) {
                        CurrentConditions(snapshot: snapshot, now: timeline.date, unit: unit)
                            .frame(width: 168, alignment: .leading)
                        if isDetailed {
                            DailyForecastList(snapshot: snapshot, now: timeline.date, unit: unit)
                        } else {
                            HourlyForecastStrip(snapshot: snapshot, now: timeline.date, unit: unit, windUnit: windUnit)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .environment(\.timeZone, snapshot.timeZone)
            } else if case .failed(let failure, _) = service.state {
                FailureMessage(failure: failure, service: service)
            } else {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading the weather…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(.white)
        .onAppear { service.pageAppeared() }
    }
}

private struct CurrentConditions: View {
    let snapshot: WeatherSnapshot
    let now: Date
    let unit: TemperatureUnit

    var body: some View {
        let current = snapshot.current
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                ConditionSymbol(condition: current.condition, isDay: current.isDay)
                    .font(.system(size: 26))
                Text(current.temperature.text(in: unit))
                    .font(.system(size: 40, weight: .medium, design: .rounded))
            }
            Text(current.condition.name)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Group {
                if let today = snapshot.today(at: now) {
                    Text("H:\(today.high.text(in: unit))  L:\(today.low.text(in: unit))")
                }
                Text("Feels like \(current.feelsLike.text(in: unit))")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white.opacity(0.55))
        }
    }
}

/// Now, from the current conditions so it matches the big temperature, then the next five hours.
/// Hours are labelled in the place's time zone, which the page puts in the environment.
private struct HourlyForecastStrip: View {
    let snapshot: WeatherSnapshot
    let now: Date
    let unit: TemperatureUnit
    let windUnit: UnitSpeed

    var body: some View {
        let current = snapshot.current
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                HourColumn(label: Text("Now"), condition: current.condition, isDay: current.isDay,
                           temperature: current.temperature.text(in: unit))
                ForEach(snapshot.hours(from: now, limit: 6).dropFirst(), id: \.time) { hour in
                    HourColumn(label: Text(hour.time, format: .dateTime.hour(.defaultDigits(amPM: .abbreviated))),
                               condition: hour.condition, isDay: hour.isDay,
                               temperature: hour.temperature.text(in: unit))
                }
            }
            .padding(.vertical, 9)
            .background(.white.opacity(0.07), in: .rect(cornerRadius: 12, style: .continuous))

            HStack(spacing: 14) {
                if let wind = current.wind {
                    Label(wind.measurement.converted(to: windUnit)
                            .formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                                    numberFormatStyle: .number.precision(.fractionLength(0)))),
                          systemImage: "wind")
                }
                if current.isDay, let uvIndex = current.uvIndex {
                    Label("UV \(Int(uvIndex.rounded()))", systemImage: "sun.max")
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.55))
            .padding(.leading, 6)
        }
    }
}

private struct HourColumn: View {
    let label: Text
    let condition: WeatherCondition
    let isDay: Bool
    let temperature: String

    var body: some View {
        VStack(spacing: 5) {
            label
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            ConditionSymbol(condition: condition, isDay: isDay)
                .font(.system(size: 17))
                .frame(height: 22)
            Text(temperature)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }
}

/// Today and the following days, each with its low-to-high range drawn on one shared scale.
private struct DailyForecastList: View {
    let snapshot: WeatherSnapshot
    let now: Date
    let unit: TemperatureUnit

    var body: some View {
        let days = Array(snapshot.days(from: now))
        let lowest = days.map(\.low.celsius).min() ?? 0
        let highest = days.map(\.high.celsius).max() ?? 0
        VStack(spacing: 0) {
            ForEach(days, id: \.date) { day in
                let isToday = snapshot.calendar.isDate(day.date, inSameDayAs: now)
                HStack(spacing: 10) {
                    Group {
                        if isToday { Text("Today") } else { Text(day.date, format: .dateTime.weekday(.abbreviated)) }
                    }
                    .frame(width: 42, alignment: .leading)
                    ConditionSymbol(condition: day.condition, isDay: true)
                        .font(.system(size: 14))
                        .frame(width: 22)
                    Text(day.low.text(in: unit))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 32, alignment: .trailing)
                    TemperatureRangeBar(low: day.low.celsius, high: day.high.celsius, lowest: lowest, highest: highest,
                                        marker: isToday ? snapshot.current.temperature.celsius : nil)
                    Text(day.high.text(in: unit))
                        .frame(width: 32, alignment: .leading)
                }
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .frame(maxHeight: .infinity)
            }
        }
    }
}

private struct TemperatureRangeBar: View {
    let low: Double
    let high: Double
    let lowest: Double
    let highest: Double
    /// The temperature now, drawn as a dot on today's bar.
    let marker: Double?

    var body: some View {
        GeometryReader { geometry in
            let span = max(highest - lowest, 1)
            let position = { (celsius: Double) in min(max((celsius - lowest) / span, 0), 1) * geometry.size.width }
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                Capsule()
                    .fill(LinearGradient(colors: [Color(celsius: low), Color(celsius: high)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(position(high) - position(low), 5))
                    .offset(x: position(low))
                if let marker {
                    Circle()
                        .fill(.white)
                        .overlay(Circle().stroke(.black, lineWidth: 1.5))
                        .frame(width: 7, height: 7)
                        .offset(x: position(marker) - 3.5)
                }
            }
        }
        .frame(height: 5)
    }
}

private struct ConditionSymbol: View {
    let condition: WeatherCondition
    let isDay: Bool

    var body: some View {
        Image(systemName: condition.symbolName(isDay: isDay))
            .symbolRenderingMode(.multicolor)
            .accessibilityLabel(condition.name)
    }
}

/// Beside the city: a spinner while updating, or a button to try again after an update failed.
private struct RefreshStatus: View {
    let service: WeatherService

    var body: some View {
        switch service.state {
        case .loading:
            ProgressView().controlSize(.mini)
        case .failed(let failure, let previous):
            Button { service.refresh() } label: {
                Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.yellow)
            }
            .buttonStyle(.plain)
            .help(helpText(failure, shownSince: previous?.fetchedAt))
        case .idle, .loaded:
            EmptyView()
        }
    }

    private func helpText(_ failure: WeatherFailure, shownSince date: Date?) -> String {
        let shown = date.map { " Showing the weather from \($0.formatted(date: .omitted, time: .shortened))." } ?? ""
        return "Couldn't update the weather. \(failure.message.detail)\(shown) Click to try again."
    }
}

/// Fills the page when there is no weather at all to show.
private struct FailureMessage: View {
    let failure: WeatherFailure
    let service: WeatherService

    var body: some View {
        let message = failure.message
        VStack(spacing: 6) {
            Image(systemName: message.symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
            Text(message.title)
                .font(.system(size: 13, weight: .semibold))
            Text(message.detail)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            HStack(spacing: 8) {
                if failure == .locationUnavailable {
                    PillButton("Open Settings") { SettingsWindowController.shared.show(pane: .weather) }
                }
                PillButton("Try Again") { service.refresh() }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PillButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.white.opacity(0.15), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private extension WeatherFailure {
    var message: (symbol: String, title: LocalizedStringKey, detail: String) {
        switch self {
        case .locationUnavailable:
            ("location.slash", "Location Not Available",
             "Mentra couldn't find where you are. Choose a city or turn on Precise Location in Weather settings.")
        case .requestFailed(let reason):
            ("exclamationmark.triangle", "Couldn't Load the Weather", reason)
        }
    }
}

private extension Color {
    /// A temperature's colour on the range bars, from icy blue to hot orange.
    init(celsius: Double) {
        switch celsius {
        case ..<0: self.init(red: 0.45, green: 0.6, blue: 1)
        case ..<10: self.init(red: 0.35, green: 0.8, blue: 0.95)
        case ..<20: self.init(red: 0.5, green: 0.85, blue: 0.45)
        case ..<28: self.init(red: 1, green: 0.8, blue: 0.3)
        default: self.init(red: 1, green: 0.5, blue: 0.3)
        }
    }
}
