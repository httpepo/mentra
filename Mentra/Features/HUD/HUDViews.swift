import SwiftUI

/// Placeholder: the HUD feature replaces this file.
struct VolumeOverlayView: View {
    let event: VolumeEvent
    let metrics: NotchMetrics

    var body: some View { GenericOverlayView(payload: event, metrics: metrics) }
}

struct BrightnessOverlayView: View {
    let event: BrightnessEvent
    let metrics: NotchMetrics

    var body: some View { GenericOverlayView(payload: event, metrics: metrics) }
}

/// HUD-specific options shown at the top of the Overlays settings pane.
struct HUDSettingsSection: View {
    var body: some View { EmptyView() }
}
