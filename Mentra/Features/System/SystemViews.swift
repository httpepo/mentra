import SwiftUI

/// Placeholder: the System feature replaces this file.
struct PowerOverlayView: View {
    let event: PowerEvent
    let metrics: NotchMetrics

    var body: some View { GenericOverlayView(payload: event, metrics: metrics) }
}

struct AirPodsOverlayView: View {
    let event: AirPodsEvent
    let metrics: NotchMetrics

    var body: some View { GenericOverlayView(payload: event, metrics: metrics) }
}

struct FocusOverlayView: View {
    let event: FocusEvent
    let metrics: NotchMetrics

    var body: some View { GenericOverlayView(payload: event, metrics: metrics) }
}
