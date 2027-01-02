import SwiftUI

struct VolumeOverlayView: View {
    let event: VolumeEvent
    let metrics: NotchMetrics

    var body: some View {
        LevelOverlay(symbolName: event.symbolName, level: event.meter ?? 0, metrics: metrics)
    }
}

struct BrightnessOverlayView: View {
    let event: BrightnessEvent
    let metrics: NotchMetrics

    var body: some View {
        LevelOverlay(symbolName: event.symbolName, level: event.level, metrics: metrics)
    }
}

private struct LevelOverlay: View {
    let symbolName: String
    let level: Double
    let metrics: NotchMetrics

    var body: some View {
        let percent = Int((min(max(level, 0), 1) * 100).rounded())
        CompactWings(metrics: metrics, wing: metrics.hudWing) {
            Image(systemName: symbolName)
                .font(.system(size: 14, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)
        } trailing: {
            HStack(spacing: 7) {
                LevelBar(level: level).frame(height: 5)
                Text("\(percent)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(percent)))
                    .frame(width: 22, alignment: .trailing)
            }
            .padding(.leading, 8)
            .padding(.trailing, 14)
        }
        .foregroundStyle(.white)
        .animation(.snappy(duration: 0.2), value: symbolName)
        .animation(.snappy(duration: 0.2), value: percent)
    }
}

struct HUDSettingsSection: View {
    @AppStorage(Prefs.replaceSystemHUD) private var replaceSystemHUD: Bool

    var body: some View {
        Section {
            Toggle("Replace System HUD", isOn: $replaceSystemHUD)
            AccessibilityAccessRows()
        } header: {
            Text("Volume and Brightness")
        } footer: {
            Text("Without this access, or with Replace System HUD off, the notch still shows volume changes, but the system HUD appears too.")
        }
    }
}

struct AccessibilityAccessRows: View {
    @State private var isGranted = AccessibilityAccess.isGranted

    var body: some View {
        LabeledContent(AccessibilityAccess.name) {
            Label {
                Text(isGranted ? "Granted" : "Not Granted")
            } icon: {
                Image(systemName: isGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(isGranted ? SettingsPalette.good : SettingsPalette.caution)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isGranted = AccessibilityAccess.isGranted
        }
        if !isGranted {
            if let steps = AccessibilityAccess.steps {
                Text(steps).foregroundStyle(SettingsPalette.note)
            }
            HStack {
                Button("Grant Access…", action: AccessibilityAccess.request)
                if AccessibilityAccess.steps == nil {
                    Button("Open Accessibility Settings…", action: AccessibilityAccess.openSettings)
                }
            }
        }
    }
}
