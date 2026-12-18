import SwiftUI

/// The battery in the `hud` island: the battery in the left wing, the percentage and its status in the right.
struct PowerOverlayView: View {
    let event: PowerEvent
    let metrics: NotchMetrics

    var body: some View {
        CompactWings(metrics: metrics, wing: metrics.hudWing) {
            BatteryGlyph(battery: event.battery)
        } trailing: {
            VStack(spacing: 0) {
                Text(event.title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(event.status)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 4)
        }
    }
}

/// A battery filled to its exact level: green on power, red when low, white otherwise, with a bolt while charging.
private struct BatteryGlyph: View {
    let battery: BatterySnapshot

    var body: some View {
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(.white.opacity(0.4), lineWidth: 1.2)
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(fill)
                    .frame(width: max(3, 22 * CGFloat(battery.percent) / 100))
                    .padding(2.5)
                if battery.isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 1)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: 27, height: 13)
            Capsule()
                .fill(.white.opacity(0.4))
                .frame(width: 2, height: 5)
        }
    }

    private var fill: Color {
        if battery.isPluggedIn { return .green }
        return battery.percent <= BatterySnapshot.lowPercent ? .red : .white
    }
}

/// Bluetooth headphones in the `medium` card: the model, its name, and a ring per battery.
struct AirPodsOverlayView: View {
    let event: AirPodsEvent
    let metrics: NotchMetrics
    @State private var bounces = 0

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: event.model.symbolName)
                .font(.system(size: 30))
                .foregroundStyle(.white)
                .frame(width: 48)
                .symbolEffect(.bounce, value: bounces)
                .onAppear { bounces += 1 }
            VStack(alignment: .leading, spacing: 2) {
                Text(event.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Connected")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            BatteryRings(battery: event.battery)
        }
        .padding(.horizontal, 22)
        .padding(.top, metrics.notch.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct BatteryRings: View {
    let battery: HeadphoneBattery

    var body: some View {
        HStack(spacing: 12) {
            switch battery {
            case .unknown:
                EmptyView()
            case .buds(let left, let right, let chargingCase):
                BatteryRing(label: "L", level: left)
                BatteryRing(label: "R", level: right)
                if let chargingCase { BatteryRing(label: "Case", level: chargingCase) }
            case .single(let level):
                BatteryRing(label: "Battery", level: level)
            }
        }
        .animation(.smooth(duration: 0.4), value: battery)
    }
}

private struct BatteryRing: View {
    let label: String
    let level: Int?

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.14), lineWidth: 3.5)
                if let level {
                    Circle()
                        .trim(from: 0, to: CGFloat(level) / 100)
                        .stroke(level <= BatterySnapshot.lowPercent ? Color.red : .white,
                                style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Text(level.map(String.init) ?? "–")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
        }
    }
}

/// Focus in the `hud` island: the mode's symbol in its tint on the left, its name or "Off" on the right.
struct FocusOverlayView: View {
    let event: FocusEvent
    let metrics: NotchMetrics
    @State private var bounces = 0

    var body: some View {
        CompactWings(metrics: metrics, wing: metrics.hudWing) {
            Image(systemName: event.mode.symbolName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(event.isOn ? event.mode.tint.color : .white.opacity(0.4))
                .symbolEffect(.bounce, value: bounces)
        } trailing: {
            Text(event.isOn ? event.mode.name : "Off")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(event.isOn ? 0.9 : 0.6))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, 4)
        }
        .task(id: event) {
            if event.isOn { bounces += 1 }
        }
    }
}

extension FocusTint {
    var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .cyan: .cyan
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .brown: .brown
        case .gray: .gray
        }
    }
}
