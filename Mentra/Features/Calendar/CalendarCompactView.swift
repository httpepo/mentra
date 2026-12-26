import SwiftUI

struct CalendarCompactView: View {
    let service: CalendarService
    let metrics: NotchMetrics

    var body: some View {
        if let featured = service.featured {
            let event = featured.event, tint = event.calendar.color.onBlack
            TimelineView(.everyMinute) { timeline in
                CompactWings(metrics: metrics) {
                    if featured.isRunning {
                        let left = event.end.timeIntervalSince(timeline.date) / event.end.timeIntervalSince(event.start)
                        TimeLeftRing(fraction: left, tint: tint, side: min(metrics.notch.height - 11, 16))
                    } else {
                        Image(systemName: "calendar")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                } trailing: {
                    Text(featured.isRunning ? event.end.timeLeft(at: timeline.date, width: .narrow)
                                            : "in \(event.start.timeLeft(at: timeline.date, width: .narrow))")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 4)
                }
            }
            .help(event.title)
        }
    }
}

private struct TimeLeftRing: View {
    let fraction: Double
    let tint: Color
    let side: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.28), lineWidth: 3)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: side, height: side)
    }
}
