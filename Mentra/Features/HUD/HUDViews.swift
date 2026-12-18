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

/// A symbol in the left wing, and a bar with the level in percent in the right wing.
/// Holding a key updates the same overlay, so the symbol, bar and number animate in place.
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

/// HUD options at the top of the Overlays settings pane.
struct HUDSettingsSection: View {
    @AppStorage(Prefs.replaceSystemHUD) private var replaceSystemHUD: Bool
    @State private var isTrusted = AXIsProcessTrusted()

    var body: some View {
        Section {
            Toggle("Replace System HUD", isOn: $replaceSystemHUD)
            LabeledContent("Accessibility Access") {
                Label {
                    Text(isTrusted ? "Granted" : "Not Granted")
                } icon: {
                    Image(systemName: isTrusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(isTrusted ? .green : .orange)
                }
            }
            if !isTrusted {
                HStack {
                    Button("Grant Access…") {
                        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
                    }
                    Button("Open Accessibility Settings…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }
            }
        } header: {
            Text("Volume and Brightness")
        } footer: {
            Text("Without Accessibility access, or with this off, the notch still shows volume changes, but the system HUD appears too.")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isTrusted = AXIsProcessTrusted()
        }
    }
}
