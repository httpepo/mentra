import AppKit
import SwiftUI

struct EventDetails: View {
    let event: CalendarEvent
    let now: Date
    let close: () -> Void

    var body: some View {
        let tint = event.calendar.color.onBlack
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                CircleButton(symbol: "chevron.left", title: "Back to Month", action: close)
                Circle().fill(tint).frame(width: 7, height: 7)
                Text(event.calendar.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            .frame(height: 18)
            .padding(.bottom, 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.system(size: 14, weight: .semibold))
                    .layoutPriority(2)
                Text(time)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .layoutPriority(1)
                if let place = event.place {
                    Text(place)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .lineLimit(2)
            .layoutPriority(1)
            GeometryReader { space in
                if let notes = event.notes, space.size.height >= 14 {
                    Text(notes)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .padding(.top, 6)
            HStack(spacing: 6) {
                if let meeting = event.meeting {
                    JoinButton(meeting: meeting)
                        .buttonStyle(CapsuleButtonStyle(fill: tint, ink: .black))
                }
                Button("Open in Calendar") {
                    NSWorkspace.shared.open(event.appURL ?? URL(string: "ical://")!)
                }
                .buttonStyle(CapsuleButtonStyle())
            }
            .padding(.top, 4)
        }
        .padding(.leading, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var time: String {
        let calendar = Calendar.autoupdatingCurrent
        let lastDay = max(event.start, event.end.addingTimeInterval(-1))
        let spansDays = !calendar.isDate(event.start, inSameDayAs: lastDay)
        let time = switch (event.isAllDay, spansDays) {
        case (true, true): (event.start..<lastDay).formatted(.interval.month(.abbreviated).day()) + " · All day"
        case (true, false): "All day"
        case (false, true): "\(event.start.dayAndTime) – \(event.end.dayAndTime)"
        case (false, false): event.start.clockTimes(to: event.end)
        }
        return event.countdown(at: now).map { "\(time) · \($0)" } ?? time
    }
}

struct JoinButton: View {
    let meeting: MeetingLink

    var body: some View {
        Button { NSWorkspace.shared.open(meeting.url) } label: {
            Label("Join", systemImage: "video.fill")
        }
        .help("Join with \(meeting.service)")
    }
}

extension CalendarEvent {
    var place: String? { location.flatMap { $0.isOnlyALink ? nil : $0 } }

    func countdown(at now: Date) -> String? {
        guard let featured = FeaturedEvent(among: [self], at: now) else { return nil }
        return featured.isRunning ? "\(end.timeLeft(at: now, width: .condensedAbbreviated)) left"
                                  : "in \(start.timeLeft(at: now, width: .condensedAbbreviated))"
    }
}

private extension Date {
    var dayAndTime: String {
        "\(formatted(.dateTime.month(.abbreviated).day())), \(formatted(date: .omitted, time: .shortened))"
            .replacing(" ", with: "\u{A0}")
    }
}

extension Date {
    func clockTimes(to end: Date) -> String {
        guard end > self else { return formatted(date: .omitted, time: .shortened) }
        if Calendar.autoupdatingCurrent.isDate(self, inSameDayAs: end) {
            return (self..<end).formatted(date: .omitted, time: .shortened)
        }
        return [self, end].map { $0.formatted(date: .omitted, time: .shortened) }.joined(separator: " – ")
    }

    func timeLeft(at now: Date, width: Duration.UnitsFormatStyle.UnitWidth) -> String {
        let minutes = max((timeIntervalSince(now) / 60).rounded(.up), 1)
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: width))
    }
}

private extension String {
    var isOnlyALink: Bool {
        let whole = NSRange(startIndex..., in: self)
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        return detector?.firstMatch(in: self, range: whole)?.range == whole
    }
}
